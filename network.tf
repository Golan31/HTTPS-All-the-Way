# App Backend VPC + subnets

resource "google_compute_network" "app_backend" {
  name                    = "app-backend-vpc"
  project                 = google_project.app_backend.project_id
  auto_create_subnetworks = false
  depends_on              = [google_project_service.app_backend_compute]
}

resource "google_compute_subnetwork" "app_backend" {
  name          = "app-backend-subnetwork"
  ip_cidr_range = "10.0.10.0/24"
  region        = var.region
  network       = google_compute_network.app_backend.id
  project       = google_project.app_backend.project_id

  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = "10.1.0.0/16"
  }
  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = "10.2.0.0/20"
  }
}

resource "google_compute_subnetwork" "app_backend_psc_nat" {
  name          = "app-backend-psc-nat"
  ip_cidr_range = "10.0.11.0/24"
  region        = var.region
  network       = google_compute_network.app_backend.id
  project       = google_project.app_backend.project_id
  purpose       = "PRIVATE_SERVICE_CONNECT"
}

# Required for regional Internal Application Load Balancer (Envoy proxies)
resource "google_compute_subnetwork" "app_backend_proxy" {
  name          = "app-backend-proxy"
  ip_cidr_range = "10.0.12.0/23"
  region        = var.region
  network       = google_compute_network.app_backend.id
  project       = google_project.app_backend.project_id
  purpose       = "REGIONAL_MANAGED_PROXY"
  role          = "ACTIVE"
}

resource "google_compute_router" "app_backend" {
  name    = "app-backend-router"
  project = google_project.app_backend.project_id
  region  = var.region
  network = google_compute_network.app_backend.id
}

resource "google_compute_router_nat" "app_backend" {
  name                               = "app-backend-nat"
  project                            = google_project.app_backend.project_id
  router                             = google_compute_router.app_backend.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
}

# Edge Gateway VPC + subnet (PSC consumer endpoint lives here)

resource "google_compute_network" "edge_gateway" {
  name                    = "edge-gateway-vpc"
  project                 = google_project.edge_gateway.project_id
  auto_create_subnetworks = false
  depends_on              = [google_project_service.edge_gateway_compute]
}

resource "google_compute_subnetwork" "edge_gateway" {
  name          = "edge-gateway-subnetwork"
  ip_cidr_range = "10.0.0.0/24"
  region        = var.region
  network       = google_compute_network.edge_gateway.id
  project       = google_project.edge_gateway.project_id
}
