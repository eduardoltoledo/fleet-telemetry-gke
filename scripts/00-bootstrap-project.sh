#!/usr/bin/env bash
# APIs, bucket do state e senha do banco no Secret Manager. Idempotente.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

log "Habilitando APIs"
gcloud services enable \
  container.googleapis.com compute.googleapis.com sqladmin.googleapis.com \
  servicenetworking.googleapis.com secretmanager.googleapis.com \
  cloudresourcemanager.googleapis.com iam.googleapis.com \
  artifactregistry.googleapis.com cloudbuild.googleapis.com

log "Bucket do state: gs://${STATE_BUCKET}"
if ! gcloud storage buckets describe "gs://${STATE_BUCKET}" >/dev/null 2>&1; then
  gcloud storage buckets create "gs://${STATE_BUCKET}" \
    --location="${REGION}" --uniform-bucket-level-access --public-access-prevention
  gcloud storage buckets update "gs://${STATE_BUCKET}" --versioning
fi
printf 'bucket = "%s"\nprefix = "fleet-telemetry/terraform"\n' "${STATE_BUCKET}" > "${TF_DIR}/backend.hcl"

log "Senha do banco no Secret Manager (${DB_SECRET_NAME})"
if ! gcloud secrets describe "${DB_SECRET_NAME}" >/dev/null 2>&1; then
  gcloud secrets create "${DB_SECRET_NAME}" --replication-policy=automatic \
    --labels=project=fleet-telemetry-test
  # Gerada aqui, nunca exibida nem gravada em disco.
  openssl rand -base64 32 | tr -d '\n/+=' | head -c 32 | \
    gcloud secrets versions add "${DB_SECRET_NAME}" --data-file=-
fi

log "OK. Próximo: scripts/10-infra.sh"
