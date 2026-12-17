# IP global fixo para o HTTPS Load Balancer (referenciado pelo Ingress).
resource "google_compute_global_address" "tb" {
  name = "${var.prefix}-tb-ip"
}

# Cloud Armor: bloqueia o Spring Actuator na borda. O endpoint /actuator/prometheus
# do ThingsBoard não exige autenticação e fica na mesma porta 8080 da UI.
resource "google_compute_security_policy" "tb" {
  name        = "${var.prefix}-tb-armor"
  description = "Borda do ThingsBoard"

  rule {
    action      = "deny(403)"
    priority    = 1000
    description = "Nega /actuator (metricas internas)"
    match {
      expr {
        expression = "request.path.lower().urlDecode().startsWith('/actuator')"
      }
    }
  }

  rule {
    action      = "allow"
    priority    = 2147483647
    description = "Padrao: permitir"
    match {
      versioned_expr = "SRC_IPS_V1"
      config {
        src_ip_ranges = ["*"]
      }
    }
  }
}

# TLS 1.2+ com cifras modernas no HTTPS LB (referenciada pelo FrontendConfig).
resource "google_compute_ssl_policy" "tb" {
  name            = "${var.prefix}-tb-tls"
  profile         = "MODERN"
  min_tls_version = "TLS_1_2"
}
