#!/usr/bin/env bash
# Variáveis comuns. Uso: source scripts/env.sh
# Nada sensível aqui: o ID do projeto vem do gcloud em tempo de execução.
set -euo pipefail
export PATH="$HOME/bin:$PATH" # terraform >= 1.11 instalado pelo 10-infra.sh, se preciso

export PROJECT_ID="${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null)}"
export REGION="${REGION:-southamerica-east1}"
export ZONE="${ZONE:-southamerica-east1-a}"
export PREFIX="${PREFIX:-fleet}"
export TF_DIR="infra/terraform"
export STATE_BUCKET="${STATE_BUCKET:-${PROJECT_ID}-tfstate}"
export DB_SECRET_NAME="tb-db-password"

# Repositório público (runbook nos alertas e imagem do simulador no GHCR).
export GH_OWNER="${GH_OWNER:-eduardoltoledo}"
export GH_REPO="${GH_REPO:-fleet-telemetry-gke}"
export RUNBOOK_URL="https://github.com/${GH_OWNER}/${GH_REPO}/blob/main/docs/runbook.md"
export SIM_IMAGE="${SIM_IMAGE:-ghcr.io/${GH_OWNER}/fleet-simulator:latest}"

# Versões dos charts: vazio = mais recente. Depois do 1º install, fixe aqui o que
# `helm list -A` mostrar e registre em docs/decisions.md.
export KPS_VERSION="${KPS_VERSION:-96.4.0}"
export LOKI_VERSION="${LOKI_VERSION:-22.1.1}"
export ALLOY_VERSION="${ALLOY_VERSION:-1.17.0}"
export PGEXP_VERSION="${PGEXP_VERSION:-8.4.0}"
export BLACKBOX_VERSION="${BLACKBOX_VERSION:-12.1.1}"

if [[ -z "${PROJECT_ID}" ]]; then
  echo "Defina o projeto: gcloud config set project <ID>" >&2
  return 1 2>/dev/null || exit 1
fi

tf_out() {
  local v; v="$(terraform -chdir="${TF_DIR}" output -raw "$1")" || { echo "terraform output $1 falhou" >&2; exit 1; }
  [[ -n "$v" && "$v" != *$'\n'* ]] || { echo "terraform output $1 inválido: $v" >&2; exit 1; }
  printf "%s" "$v"
}
ver_flag() { [[ -n "$1" ]] && echo "--version $1" || true; }
log() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
