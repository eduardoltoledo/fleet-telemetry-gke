#!/usr/bin/env bash
# Destrói tudo. Ordem importa: recursos criados pelo Kubernetes (LB do Ingress, discos dos
# PVCs) não estão no state do Terraform e ficariam cobrando.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

read -r -p "Destruir TODO o ambiente de ${PROJECT_ID}? Digite 'destruir': " ok
[[ "${ok}" == "destruir" ]] || exit 1

log "Removendo Ingress (libera o LB) e releases Helm"
kubectl -n thingsboard delete ingress tb-https --ignore-not-found --wait=true || true
helm uninstall alloy loki -n logging || true
helm uninstall kps pg-exporter blackbox -n monitoring || true

log "Removendo PVCs (discos)"
kubectl delete pvc --all -n monitoring --wait=true || true
kubectl delete pvc --all -n logging --wait=true || true
sleep 60 # tempo para o controller liberar NEGs e discos

log "terraform destroy"
export TF_VAR_project_id="${PROJECT_ID}"
export TF_VAR_authorized_cidrs='["127.0.0.1/32"]'
export TF_VAR_db_password="unused"
terraform -chdir="${TF_DIR}" destroy -input=false -auto-approve

log "Conferir sobras (devem vir vazias)"
gcloud compute disks list --filter="labels.project=fleet-telemetry-test OR name~^pvc-"
gcloud compute forwarding-rules list
gcloud compute addresses list
echo "Por fim, se quiser: gcloud storage rm -r gs://${STATE_BUCKET} e gcloud secrets delete ${DB_SECRET_NAME}"
