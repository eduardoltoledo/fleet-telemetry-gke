#!/usr/bin/env bash
# Namespaces (com Pod Security) e Secrets do cluster, a partir do Secret Manager.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

log "Namespaces"
kubectl apply -f k8s/namespaces.yaml

log "Secrets (valores nunca passam pelo git nem pelo terminal)"
DB_PASS="$(gcloud secrets versions access latest --secret="${DB_SECRET_NAME}")"

kubectl -n thingsboard create secret generic tb-node-db-secret \
  --from-literal=SPRING_DATASOURCE_PASSWORD="${DB_PASS}" \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl -n monitoring create secret generic pg-exporter-secret \
  --from-literal=password="${DB_PASS}" \
  --dry-run=client -o yaml | kubectl apply -f -
unset DB_PASS

if ! kubectl -n monitoring get secret grafana-admin >/dev/null 2>&1; then
  kubectl -n monitoring create secret generic grafana-admin \
    --from-literal=admin-user=admin \
    --from-literal=admin-password="$(openssl rand -base64 24)"
fi

log "OK. Próximo: scripts/30-thingsboard.sh"
