# Internal VIP for the regional HTTPS Application LB (on the app subnet, not proxy-only)

resource "google_compute_address" "app_backend" {
  name         = "app-backend-ip"
  project      = google_project.app_backend.project_id
  region       = var.region
  address_type = "INTERNAL"
  ip_version   = "IPV4"
  subnetwork   = google_compute_subnetwork.app_backend.id
  purpose      = "SHARED_LOADBALANCER_VIP"
}

resource "google_compute_region_ssl_certificate" "app_backend" {
  name_prefix = "app-backend-cert-"
  project     = google_project.app_backend.project_id
  region      = var.region
  private_key = tls_private_key.app_backend.private_key_pem
  certificate = tls_self_signed_cert.app_backend.cert_pem

  lifecycle {
    create_before_destroy = true
  }
}

# Allow Google health checkers to reach nginx pods on 443
resource "google_compute_firewall" "app_backend_lb_health" {
  name    = "app-backend-allow-lb-health"
  project = google_project.app_backend.project_id
  network = google_compute_network.app_backend.name

  direction = "INGRESS"
  priority  = 1000

  allow {
    protocol = "tcp"
    ports    = ["443"]
  }

  source_ranges = [
    "130.211.0.0/22",
    "35.191.0.0/16",
    google_compute_subnetwork.app_backend_proxy.ip_cidr_range, # ILB Envoy proxies
  ]
}

resource "google_compute_region_health_check" "app_backend" {
  name    = "app-backend-https-hc"
  project = google_project.app_backend.project_id
  region  = var.region

  timeout_sec         = 5
  check_interval_sec  = 10
  healthy_threshold   = 2
  unhealthy_threshold = 3

  https_health_check {
    port               = 443
    request_path       = "/"
    host               = var.app_domain
    port_specification = "USE_FIXED_PORT"
  }
}

# Zonal NEGs created by GKE from the ingress-nginx Service annotation
data "kubernetes_service_v1" "ingress_nginx" {
  metadata {
    name      = "ingress-nginx-controller"
    namespace = "ingress-nginx"
  }

  depends_on = [helm_release.ingress_nginx]
}

locals {
  # GKE writes neg-status with zones[]; with a named NEG, port 443 is a string name.
  # Always build map(zone => name) — no conditionals (avoids inconsistent ternary types).
  nginx_neg_status = try(
    jsondecode(data.kubernetes_service_v1.ingress_nginx.metadata[0].annotations["cloud.google.com/neg-status"]),
    {}
  )

  nginx_neg_by_zone = {
    for z in try(tolist(local.nginx_neg_status.zones), []) :
    z => "ingress-nginx-443-neg"
  }
}

data "google_compute_network_endpoint_group" "ingress_nginx" {
  for_each = local.nginx_neg_by_zone

  name    = each.value
  zone    = each.key
  project = google_project.app_backend.project_id
}

resource "google_compute_region_backend_service" "app_backend" {
  name                  = "app-backend-https-backend"
  project               = google_project.app_backend.project_id
  region                = var.region
  protocol              = "HTTPS"
  load_balancing_scheme = "INTERNAL_MANAGED"
  timeout_sec           = 30
  health_checks         = [google_compute_region_health_check.app_backend.id]

  dynamic "backend" {
    for_each = data.google_compute_network_endpoint_group.ingress_nginx
    content {
      group                 = backend.value.id
      balancing_mode        = "RATE"
      max_rate_per_endpoint = 100
      capacity_scaler       = 1.0
    }
  }

  depends_on = [
    google_compute_subnetwork.app_backend_proxy,
    kubernetes_ingress_v1.hello,
  ]
}

resource "google_compute_region_url_map" "app_backend" {
  name            = "app-backend-url-map"
  project         = google_project.app_backend.project_id
  region          = var.region
  default_service = google_compute_region_backend_service.app_backend.id
}

resource "google_compute_region_target_https_proxy" "app_backend" {
  name             = "app-backend-https-proxy"
  project          = google_project.app_backend.project_id
  region           = var.region
  url_map          = google_compute_region_url_map.app_backend.id
  ssl_certificates = [google_compute_region_ssl_certificate.app_backend.id]
}

resource "google_compute_forwarding_rule" "app_backend_https" {
  name                  = "app-backend-https-fr"
  project               = google_project.app_backend.project_id
  region                = var.region
  ip_protocol           = "TCP"
  load_balancing_scheme = "INTERNAL_MANAGED"
  port_range            = "443"
  ip_address            = google_compute_address.app_backend.id
  network               = google_compute_network.app_backend.id
  subnetwork            = google_compute_subnetwork.app_backend.id
  target              = google_compute_region_target_https_proxy.app_backend.id
  allow_global_access = true

  depends_on = [google_compute_subnetwork.app_backend_proxy]
}

# Publish the Internal HTTPS LB to Edge Gateway via PSC
resource "google_compute_service_attachment" "app_backend" {
  name                  = "app-backend-psc"
  project               = google_project.app_backend.project_id
  region                = var.region
  description           = "PSC producer for App Backend Internal HTTPS LB"
  enable_proxy_protocol = false
  connection_preference = "ACCEPT_MANUAL"
  nat_subnets           = [google_compute_subnetwork.app_backend_psc_nat.id]
  target_service        = google_compute_forwarding_rule.app_backend_https.id

  consumer_accept_lists {
    project_id_or_num = google_project.edge_gateway.number
    connection_limit  = 10
  }
}

