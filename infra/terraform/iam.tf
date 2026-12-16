# Service account dedicada aos nós, com o mínimo para logs e métricas do GKE.
# Evita a SA padrão do Compute Engine (papel Editor no projeto).
resource "google_service_account" "nodes" {
  account_id   = "${var.prefix}-gke-nodes"
  display_name = "GKE nodes (minimo privilegio)"
}

locals {
  node_roles = [
    "roles/logging.logWriter",
    "roles/monitoring.metricWriter",
    "roles/monitoring.viewer",
    "roles/stackdriver.resourceMetadata.writer",
  ]
}

resource "google_project_iam_member" "nodes" {
  for_each = toset(local.node_roles)
  project  = var.project_id
  role     = each.value
  member   = "serviceAccount:${google_service_account.nodes.email}"
}
