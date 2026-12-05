# PSC consumer NEG — connects Edge Gateway GLB to App Backend's service attachment

resource "google_compute_region_network_endpoint_group" "edge_gateway_psc" {
  name                  = "edge-gateway-psc-neg"
  project               = google_project.edge_gateway.project_id
  region                = var.region
  network_endpoint_type = "PRIVATE_SERVICE_CONNECT"
  psc_target_service    = google_compute_service_attachment.app_backend.self_link
  network               = google_compute_network.edge_gateway.id
  subnetwork            = google_compute_subnetwork.edge_gateway.id
}
