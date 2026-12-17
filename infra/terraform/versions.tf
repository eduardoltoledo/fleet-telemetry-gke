terraform {
  # >= 1.11: atributos write-only (password_wo) e variáveis efêmeras.
  required_version = ">= 1.11"

  required_providers {
    google = {
      source = "hashicorp/google"
      # 7.x: a 8.0 saiu há pouco e muda bastante coisa.
      version = "~> 7.0"
    }
  }

  # Bucket informado em tempo de init: terraform init -backend-config=backend.hcl
  backend "gcs" {}
}

provider "google" {
  project        = var.project_id
  region         = var.region
  default_labels = var.labels
}
