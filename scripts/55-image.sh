#!/usr/bin/env bash
# Build da imagem do simulador no Cloud Build e push para o Artifact Registry.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

gcloud builds submit simulator --tag "${SIM_IMAGE}" --quiet
echo "Imagem: ${SIM_IMAGE}"
