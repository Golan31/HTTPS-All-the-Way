# Cloud Armor (WAF) — attached later to the global HTTPS backend service

resource "google_compute_security_policy" "edge_gateway" {
  name    = "edge-gateway-armor"
  project = google_project.edge_gateway.project_id
  type    = "CLOUD_ARMOR"

  rule {
    action   = "deny(403)"
    priority = 1000
    match {
      expr {
        expression = "evaluatePreconfiguredWaf('sqli-v33-stable')"
      }
    }
    description = "Deny SQL injection"
  }

  rule {
    action   = "allow"
    priority = 2147483647
    match {
      versioned_expr = "SRC_IPS_V1"
      config {
        src_ip_ranges = ["*"]
      }
    }
    description = "Default allow"
  }
}
