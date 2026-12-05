# HTTPS All The Way

End-to-end HTTPS on Google Cloud across **two projects**, linked by **Private Service Connect (PSC)**.

External clients hit a hardened edge in one project; application traffic is delivered privately into a second project that runs GKE, nginx Ingress, and a sample app — with TLS terminated and re-encrypted at every hop.

```
Internet client
    │  HTTPS
    ▼
Cloud Armor  →  Global External HTTPS LB  (Edge Gateway project)
    │  HTTPS over PSC
    ▼
PSC service attachment
    │
    ▼
Internal HTTPS LB  →  nginx Ingress (NEG)  →  hello-app  (App Backend project / GKE)
```

---

## Architecture overview

| Layer | Project | Role |
|-------|---------|------|
| **Edge Gateway** | `edge-gateway-*` | Public front door: Cloud Armor, global HTTPS LB, PSC consumer |
| **App Backend** | `app-backend-*` | Private workload: GKE Autopilot, nginx, Internal HTTPS LB, PSC producer |

Both projects live under a shared folder **HTTPS All The Way** in the GCP organization.

### Why two projects?

- **Separation of duties**: edge/WAF exposure is isolated from the cluster and app.
- **PSC** publishes the internal HTTPS load balancer without VPC peering or public app endpoints.
- Matches a common enterprise pattern: shared edge/platform project + application project.

### HTTPS all the way

| Hop | Encryption |
|-----|------------|
| Client → Edge global HTTPS LB | TLS (Edge cert) |
| Edge backend → PSC → Internal HTTPS LB | TLS (App Backend cert) |
| Internal LB → nginx pods (NEG) | TLS (nginx / Ingress cert) |
| nginx → hello-app | HTTP inside the cluster (TLS already terminated at Ingress) |

---

## Project layout (Terraform)

| File | Purpose |
|------|---------|
| `versions.tf` | Terraform + providers (`google`, `random`, `tls`, `helm`, `kubernetes`) |
| `variables.tf` | Org, billing, region/zone, domains |
| `random.tf` | Unique suffixes for project IDs |
| `main.tf` | Folder, projects, API enablement |
| `network.tf` | VPCs, subnets, Cloud Router/NAT |
| `edge_armor.tf` | Cloud Armor security policy |
| `edge_lb.tf` | Global IP, cert, HTTPS LB stack |
| `edge_psc.tf` | PSC consumer NEG |
| `gke.tf` | Autopilot cluster + ingress-nginx Helm release |
| `app.tf` | TLS secrets, hello-app Deployment/Service/Ingress |
| `app_lb.tf` | Internal HTTPS LB, health firewall, PSC service attachment |
| `outputs.tf` | Project IDs, Edge IP/URL, ILB IP, PSC attachment |

---

## Edge Gateway (Project A)

### Network

- VPC: `edge-gateway-vpc` (custom mode)
- Subnet: `edge-gateway-subnetwork` (`10.0.0.0/24`) — used by the PSC consumer NEG

### Cloud Armor

Global backend security policy `edge-gateway-armor`:

- Priority `1000`: deny SQL injection (`sqli-v33-stable` preconfigured WAF)
- Default rule: allow all

Attached to the global HTTPS **backend service** (not the subnet).

### Global External Application Load Balancer

| Resource | Name / notes |
|----------|----------------|
| Global external IP | `edge-gateway-ip` |
| TLS | Self-signed lab cert (`var.edge_domain`) via `tls` provider |
| Backend service | `EXTERNAL_MANAGED`, protocol **HTTPS**, Armor attached |
| Backend | PSC NEG `edge-gateway-psc-neg` |
| URL map → HTTPS proxy → forwarding rule | Port **443** |

`EXTERNAL_MANAGED` is required so the LB can use a **Private Service Connect NEG** (classic global HTTP(S) LB does not support PSC NEGs).

### PSC consumer

`google_compute_region_network_endpoint_group` with:

- `network_endpoint_type = "PRIVATE_SERVICE_CONNECT"`
- `psc_target_service` = App Backend service attachment
- Network/subnet = Edge VPC/subnet

This establishes the private connection used as the Edge LB backend.

---

## App Backend (Project B)

### Network

| Subnet | CIDR | Purpose |
|--------|------|---------|
| `app-backend-subnetwork` | `10.0.10.0/24` | GKE nodes + Internal LB VIP |
| Secondary `pods` | `10.1.0.0/16` | VPC-native pod IPs |
| Secondary `services` | `10.2.0.0/20` | Cluster services |
| `app-backend-psc-nat` | `10.0.11.0/24` | PSC producer NAT (`purpose = PRIVATE_SERVICE_CONNECT`) |
| `app-backend-proxy` | `10.0.12.0/23` | Regional managed proxy (`REGIONAL_MANAGED_PROXY`, `ACTIVE`) |

Also:

- **Cloud Router + Cloud NAT** — required so private GKE nodes can pull images
- Firewall `app-backend-allow-lb-health` allows TCP `443` from:
  - Google health-check ranges (`35.191.0.0/16`, `130.211.0.0/22`)
  - Proxy-only subnet (`10.0.12.0/23`) for real ILB→NEG traffic

### GKE Autopilot

- Cluster: `app-backend-gke` (regional)
- Private nodes, public control plane endpoint (simpler `kubectl` / providers)
- VPC-native with the pod/service secondary ranges above

### nginx Ingress (Helm)

- Chart: `ingress-nginx`
- Service type: **ClusterIP** (no public LB from the chart)
- NEG annotation exposes port **443** as named NEG `ingress-nginx-443-neg`
- Those zonal NEGs are backends for the Internal HTTPS LB

### Sample application

- Deployment/Service: `hello-app` (Google sample image on port 8080)
- Ingress (`ingressClassName: nginx`) routes `/` to the service
- Lab TLS secrets for Ingress (`hello-app-tls`) and optional nginx default cert material

### Internal HTTPS Application Load Balancer

| Piece | Detail |
|-------|--------|
| Internal IP | `app-backend-ip` on app subnet (`SHARED_LOADBALANCER_VIP`) |
| Regional SSL cert | Self-signed (`var.app_domain`) |
| Health check | HTTPS `:443` `/` with Host `var.app_domain` |
| Backend service | `INTERNAL_MANAGED`, protocol **HTTPS**, RATE mode → nginx NEGs |
| URL map → regional HTTPS proxy → forwarding rule | Port **443** |
| `allow_global_access` | **true** (required for a **global** PSC consumer LB) |

### PSC producer

`google_compute_service_attachment` `app-backend-psc`:

- Targets the Internal HTTPS forwarding rule
- NAT subnet: `app-backend-psc-nat`
- `ACCEPT_MANUAL` with Edge Gateway project on the accept list

---

## Traffic path (detailed)

1. Client opens `https://<edge_gateway_ip>` (browser warns on self-signed Edge cert).
2. Cloud Armor evaluates the request on the Edge backend service.
3. Edge HTTPS proxy terminates client TLS, then opens **HTTPS** to the PSC NEG.
4. PSC delivers traffic into App Backend’s service attachment → Internal HTTPS LB (`allow_global_access`).
5. Internal LB terminates TLS (App Backend cert), re-encrypts to nginx pod endpoints in the NEG.
6. nginx terminates TLS and proxies HTTP to `hello-app`.
7. Response returns along the same path.

---

## Prerequisites

- Terraform `>= 1.5`
- GCP org permissions to create folders/projects and attach billing
- Authenticated `gcloud` / Application Default Credentials for Terraform
- APIs enabled by Terraform: Compute Engine, Kubernetes Engine (per project as coded)

### Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `org_id` | set in `variables.tf` | GCP organization ID |
| `billing_account_id` | set in `variables.tf` | Billing account |
| `region` / `zone` | `us-central1` / `us-central1-a` | Primary region |
| `edge_domain` | `edge.https-all-the-way.local` | CN/SAN on Edge cert |
| `app_domain` | `app.https-all-the-way.local` | CN/SAN on App cert / Ingress |

Prefer overriding org/billing via `-var` or a gitignored `*.tfvars` file rather than committing account IDs.

---

## Usage

```bash
terraform init
terraform plan
terraform apply
```

Useful outputs after apply:

```bash
terraform output edge_gateway_url
terraform output edge_gateway_ip
terraform output app_backend_project_id
terraform output edge_gateway_project_id
```

Open the Edge URL in a browser (accept the self-signed certificate warning). You should reach the hello-app response through the full HTTPS + PSC path.

---

## Operational notes

- **Self-signed certificates** are for lab use. Replace with Google-managed or Certificate Manager certs for production and real DNS.
- **PSC + global consumer** requires `allow_global_access = true` on the producer Internal HTTPS forwarding rule. Changing that forces FR replacement; the service attachment must be removed first (resource-in-use), then recreated.
- **Health checks vs data plane**: Google HC ranges probe the NEGs; Envoy proxies send real traffic from the **proxy-only subnet**. Both must be allowed to `:443`.
- **Private GKE nodes** need Cloud NAT (or equivalent) or image pulls and Helm charts fail.
- Helm/Kubernetes providers authenticate to the cluster endpoint using the Google access token and cluster CA from Terraform state.

---

## Destroy

```bash
terraform destroy
```

Destroy can take a long time (GKE, forwarding rules, PSC). If a forwarding rule is stuck because of a service attachment, remove/destroy the attachment first, then the forwarding rule.

---

## License

Lab / educational project — use and adapt as needed.
