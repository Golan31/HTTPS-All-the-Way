# Shared lab TLS material for nginx + Internal HTTPS LB

resource "tls_private_key" "app_backend" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "app_backend" {
  private_key_pem = tls_private_key.app_backend.private_key_pem

  subject {
    common_name  = var.app_domain
    organization = "HTTPS All The Way"
  }

  validity_period_hours = 8760

  allowed_uses = [
    "key_encipherment",
    "digital_signature",
    "server_auth",
  ]

  dns_names = [var.app_domain]
}

resource "kubernetes_secret" "app_backend_tls" {
  metadata {
    name      = "app-backend-tls"
    namespace = "ingress-nginx"
  }

  type = "kubernetes.io/tls"

  data = {
    "tls.crt" = tls_self_signed_cert.app_backend.cert_pem
    "tls.key" = tls_private_key.app_backend.private_key_pem
  }
  depends_on = [helm_release.ingress_nginx]
}

# Minimal app so HTTPS health checks and end-to-end path return 200

resource "kubernetes_deployment" "hello" {
  metadata {
    name      = "hello-app"
    namespace = "default"
    labels = {
      app = "hello-app"
    }
  }

  spec {
    replicas = 1

    selector {
      match_labels = {
        app = "hello-app"
      }
    }

    template {
      metadata {
        labels = {
          app = "hello-app"
        }
      }

      spec {
        container {
          name  = "hello-app"
          image = "us-docker.pkg.dev/google-samples/containers/gke/hello-app:1.0"

          port {
            container_port = 8080
          }
        }
      }
    }
  }

  depends_on = [google_container_cluster.app_backend]
}

resource "kubernetes_service" "hello" {
  metadata {
    name      = "hello-app"
    namespace = "default"
  }

  spec {
    selector = {
      app = "hello-app"
    }

    port {
      name        = "http"
      port        = 80
      target_port = 8080
    }
  }

  depends_on = [kubernetes_deployment.hello]
}

resource "kubernetes_ingress_v1" "hello" {
  metadata {
    name      = "hello-app"
    namespace = "default"
  }

  spec {
    ingress_class_name = "nginx"

    tls {
      hosts       = [var.app_domain]
      secret_name = "hello-app-tls"
    }

    # No host filter — ILB health checks and IP-based curls still hit the app
    rule {
      http {
        path {
          path      = "/"
          path_type = "Prefix"

          backend {
            service {
              name = kubernetes_service.hello.metadata[0].name
              port {
                number = 80
              }
            }
          }
        }
      }
    }
  }

  depends_on = [
    helm_release.ingress_nginx,
    kubernetes_secret.hello_tls,
  ]
}

resource "kubernetes_secret" "hello_tls" {
  metadata {
    name      = "hello-app-tls"
    namespace = "default"
  }

  type = "kubernetes.io/tls"

  data = {
    "tls.crt" = tls_self_signed_cert.app_backend.cert_pem
    "tls.key" = tls_private_key.app_backend.private_key_pem
  }

  depends_on = [google_container_cluster.app_backend]
}
