#!/usr/bin/env bash
# Terraform (rede, GKE, Cloud SQL, registry, borda) + kubeconfig.
# EXTRA_CIDRS='"x.x.x.x/32"' libera outro IP no control plane além do atual.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

# Terraform >= 1.11 (atributos write-only). Instala em ~/bin se o do Cloud Shell for antigo.
TF_MIN="1.11.0"; TF_WANT="${TF_WANT:-1.11.4}"
TF_CUR="$(terraform version -json 2>/dev/null | python3 -c 'import sys,json;print(json.load(sys.stdin)["terraform_version"])' 2>/dev/null || echo 0)"
if [[ "$(printf '%s\n%s\n' "${TF_MIN}" "${TF_CUR}" | sort -V | head -1)" != "${TF_MIN}" ]]; then
  log "Terraform ${TF_CUR} < ${TF_MIN}: instalando ${TF_WANT} em ~/bin"
  mkdir -p ~/bin && cd /tmp
  curl -sSLO "https://releases.hashicorp.com/terraform/${TF_WANT}/terraform_${TF_WANT}_linux_amd64.zip"
  curl -sSLO "https://releases.hashicorp.com/terraform/${TF_WANT}/terraform_${TF_WANT}_SHA256SUMS"
  grep "linux_amd64.zip" "terraform_${TF_WANT}_SHA256SUMS" | sha256sum -c -
  unzip -o -q "terraform_${TF_WANT}_linux_amd64.zip" -d ~/bin && cd - >/dev/null
  export PATH="$HOME/bin:$PATH"
fi
terraform version | head -1

# O control plane só aceita o IP de onde o script roda (no Cloud Shell ele muda por sessão).
MY_IP="$(curl -s https://checkip.amazonaws.com | tr -d '\n')"
export TF_VAR_project_id="${PROJECT_ID}"
export TF_VAR_authorized_cidrs="[\"${MY_IP}/32\"${EXTRA_CIDRS:+,${EXTRA_CIDRS}}]"
export TF_VAR_db_password="$(gcloud secrets versions access latest --secret="${DB_SECRET_NAME}")"

log "terraform init/plan/apply (authorized: ${MY_IP}/32)"
terraform -chdir="${TF_DIR}" init -backend-config=backend.hcl -input=false
terraform -chdir="${TF_DIR}" plan -input=false -out=tfplan
terraform -chdir="${TF_DIR}" apply -input=false tfplan
rm -f "${TF_DIR}/tfplan"

log "kubeconfig"
gcloud container clusters get-credentials "$(tf_out cluster_name)" --zone "${ZONE}"
kubectl get nodes -o wide

log "OK. Próximo: scripts/20-cluster-base.sh"
