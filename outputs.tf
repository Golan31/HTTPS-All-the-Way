output "edge_gateway_project_id" {
  value       = google_project.edge_gateway.project_id
  description = "Edge Gateway project ID"
}

output "app_backend_project_id" {
  value       = google_project.app_backend.project_id
  description = "App Backend project ID"
}

output "edge_gateway_ip" {
  value       = google_compute_global_address.edge_gateway.address
  description = "Public IP of the Edge Gateway HTTPS load balancer"
}

output "edge_gateway_domain" {
  value       = var.edge_domain
  description = "Domain name on the Edge Gateway TLS certificate"
}

output "edge_gateway_url" {
  value       = "https://${google_compute_global_address.edge_gateway.address}"
  description = "HTTPS URL using the reserved global IP (self-signed cert)"
}

output "app_backend_ilb_ip" {
  value       = google_compute_address.app_backend.address
  description = "Internal IP of the App Backend HTTPS load balancer"
}

output "app_backend_psc_attachment" {
  value       = google_compute_service_attachment.app_backend.self_link
  description = "PSC service attachment self link consumed by Edge Gateway"
}
