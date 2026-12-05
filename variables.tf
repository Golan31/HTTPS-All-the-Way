variable "org_id" {
  type        = string
  default     = "147071533229"
  description = "GCP organization ID"
}

variable "billing_account_id" {
  type        = string
  default     = "01FBBA-7BF7A9-B45CBC"
  description = "GCP billing account ID"
}

variable "region" {
  type    = string
  default = "us-central1"
}

variable "zone" {
  type    = string
  default = "us-central1-a"
}

variable "edge_domain" {
  type        = string
  default     = "edge.https-all-the-way.local"
  description = "Hostname embedded in the Edge Gateway TLS certificate"
}

variable "app_domain" {
  type        = string
  default     = "app.https-all-the-way.local"
  description = "Hostname for the App Backend TLS certificate and nginx Ingress"
}
