# Main Folder
resource "google_folder" "https_all_the_way" {
  display_name = "HTTPS All The Way"
  parent       = "organizations/${var.org_id}"
}

# Two Projects
resource "google_project" "app_backend" {
  name            = "App Backend"
  project_id      = "app-backend-${random_id.projects_suffix[0].hex}"
  folder_id       = google_folder.https_all_the_way.id
  billing_account = var.billing_account_id
}

resource "google_project" "edge_gateway" {
  name            = "Edge Gateway"
  project_id      = "edge-gateway-${random_id.projects_suffix[1].hex}"
  folder_id       = google_folder.https_all_the_way.id
  billing_account = var.billing_account_id
}

# Compute Service
resource "google_project_service" "app_backend_compute" {
  project = google_project.app_backend.project_id
  service = "compute.googleapis.com"
}

resource "google_project_service" "edge_gateway_compute" {
  project = google_project.edge_gateway.project_id
  service = "compute.googleapis.com"
}

# Container Service
resource "google_project_service" "app_backend_container" {
  project = google_project.app_backend.project_id
  service = "container.googleapis.com"
}