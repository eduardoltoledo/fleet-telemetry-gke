#!/usr/bin/env bash
# B4: cria os 20 caminhões no ThingsBoard e sobe o simulador.
# Pede as credenciais do Tenant Admin no terminal (não ficam em arquivo nem no histórico).
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

read -r -p "E-mail do Tenant Admin: " TB_USER
read -r -s -p "Senha do Tenant Admin: " TB_PASSWORD; echo
export TB_USER TB_PASSWORD

log "Port-forward temporário para a API"
kubectl -n thingsboard port-forward svc/tb-node 18080:8080 >/dev/null 2>&1 &
PF=$!
trap 'kill ${PF} 2>/dev/null || true' EXIT
sleep 4

log "Provisionando devices (tokens direto para um Secret)"
TB_URL=http://localhost:18080 python3 simulator/provision.py \
  | kubectl -n thingsboard create secret generic sim-device-tokens \
      --from-file=tokens.json=/dev/stdin --dry-run=client -o yaml \
  | kubectl apply -f -
unset TB_PASSWORD

log "Deploy do simulador (${SIM_IMAGE})"
envsubst '${SIM_IMAGE}' < k8s/simulator/deployment.yaml | kubectl apply -f -
kubectl -n thingsboard rollout restart deployment/fleet-simulator
kubectl -n thingsboard rollout status deployment/fleet-simulator --timeout=3m
kubectl -n thingsboard logs deploy/fleet-simulator --tail=20
