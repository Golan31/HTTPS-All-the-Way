# Global external static IP for the HTTPS front door

resource "google_compute_global_address" "edge_gateway" {
  name         = "edge-gateway-ip"
  project      = google_project.edge_gateway.project_id
  address_type = "EXTERNAL"
  ip_version   = "IPV4"
}

# Lab SSL cert (self-signed).

resource "tls_private_key" "edge_gateway" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "edge_gateway" {
  private_key_pem = tls_private_key.edge_gateway.private_key_pem

  subject {
    common_name  = var.edge_domain
    organization = "HTTPS All The Way"
  }

  validity_period_hours = 8760

  allowed_uses = [
    "key_encipherment",
    "digital_signature",
    "server_auth",
  ]

  dns_names = [var.edge_domain]
}

resource "google_compute_ssl_certificate" "edge_gateway" {
  name_prefix = "edge-gateway-cert-"
  project     = google_project.edge_gateway.project_id
  private_key = tls_private_key.edge_gateway.private_key_pem
  certificate = tls_self_signed_cert.edge_gateway.cert_pem

  lifecycle {
    create_before_destroy = true
  }
}

# Backend service: HTTPS to PSC, Cloud Armor attached.
# Health checks are not used with PSC NEG backends.

resource "google_compute_backend_service" "edge_gateway" {
  name                  = "edge-gateway-backend"
  project               = google_project.edge_gateway.project_id
  protocol              = "HTTPS"
  port_name             = "https"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  timeout_sec           = 30
  security_policy = google_compute_security_policy.edge_gateway.id

  backend {
    group           = google_compute_region_network_endpoint_group.edge_gateway_psc.id
    capacity_scaler = 1.0
  }
}

resource "google_compute_url_map" "edge_gateway" {
  name            = "edge-gateway-url-map"
  project         = google_project.edge_gateway.project_id
  default_service = google_compute_backend_service.edge_gateway.id
}

resource "google_compute_target_https_proxy" "edge_gateway" {
  name             = "edge-gateway-https-proxy"
  project          = google_project.edge_gateway.project_id
  url_map          = google_compute_url_map.edge_gateway.id
  ssl_certificates = [google_compute_ssl_certificate.edge_gateway.id]
}

resource "google_compute_global_forwarding_rule" "edge_gateway" {
  name                  = "edge-gateway-https-fr"
  project               = google_project.edge_gateway.project_id
  ip_protocol           = "TCP"
  load_balancing_scheme = "EXTERNAL_MANAGED"
  port_range            = "443"
  target                = google_compute_target_https_proxy.edge_gateway.id
  ip_address            = google_compute_global_address.edge_gateway.id
}
