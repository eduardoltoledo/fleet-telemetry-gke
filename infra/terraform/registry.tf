# Registry das imagens próprias (simulador). Build via Cloud Build, dentro do projeto.
resource "google_artifact_registry_repository" "fleet" {
  repository_id = "fleet"
  location      = var.region
  format        = "DOCKER"
  description   = "Imagens do teste"
}

# Nós leem só este repositório (escopo do repo, não do projeto).
resource "google_artifact_registry_repository_iam_member" "nodes_reader" {
  repository = google_artifact_registry_repository.fleet.name
  location   = google_artifact_registry_repository.fleet.location
  role       = "roles/artifactregistry.reader"
  member     = "serviceAccount:${google_service_account.nodes.email}"
}

# O repositório foi criado com gcloud antes de entrar no código; o import o adota no próximo apply.
import {
  to = google_artifact_registry_repository.fleet
  id = "projects/${var.project_id}/locations/${var.region}/repositories/fleet"
}
