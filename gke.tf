resource "google_container_cluster" "app_backend" {
  name     = "app-backend-gke"
  project  = google_project.app_backend.project_id
  location = var.region

  enable_autopilot = true
  network          = google_compute_network.app_backend.id
  subnetwork       = google_compute_subnetwork.app_backend.id

  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"
    services_secondary_range_name = "services"
  }

  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = false # keep public control plane for easy kubectl
  }

  deletion_protection = false
  depends_on          = [google_project_service.app_backend_container]
}

resource "helm_release" "ingress_nginx" {
  name       = "ingress-nginx"
  repository = "https://kubernetes.github.io/ingress-nginx"
  chart      = "ingress-nginx"
  namespace = "ingress-nginx"
  create_namespace = true

    values = [
    <<-EOF
    controller:
      service:
        type: ClusterIP
        annotations:
          cloud.google.com/neg: '{"exposed_ports":{"443":{"name":"ingress-nginx-443-neg"}}}'
    EOF
  ]

  depends_on = [
    google_container_cluster.app_backend,
    google_compute_router_nat.app_backend
  ]
}