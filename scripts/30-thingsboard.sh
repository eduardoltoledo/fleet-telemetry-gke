#!/usr/bin/env bash
# B3: instala o schema (uma vez, sem dados de demo) e sobe o tb-node.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

export DB_PRIVATE_IP="$(tf_out db_private_ip)"
export PSA_CIDR="$(tf_out psa_cidr)"
export ARMOR_POLICY="$(tf_out armor_policy_name)"
RENDERED="$(mktemp)"
# Lista explícita de variáveis: o envsubst não toca em "$JAVA_OPTS" e afins do conf oficial.
kubectl kustomize k8s/thingsboard/overlays/gke | envsubst '${DB_PRIVATE_IP} ${PSA_CIDR} ${ARMOR_POLICY}' > "${RENDERED}"

log "Configs e políticas de rede"
# ConfigMaps, NetworkPolicies e BackendConfig levam o label tb-config=true; o StatefulSet não.
kubectl apply -f "${RENDERED}" -l tb-config=true

if ! kubectl -n thingsboard get configmap tb-installed >/dev/null 2>&1; then
  log "Instalando schema (pod tb-db-setup, sem --loadDemo). Leva alguns minutos."
  kubectl kustomize k8s/thingsboard/install | kubectl apply -f -
  kubectl -n thingsboard wait --for=condition=Ready pod/tb-db-setup --timeout=300s
  kubectl -n thingsboard exec tb-db-setup -- sh -c \
    'export INSTALL_TB=true; export LOAD_DEMO=false; start-tb-node.sh; touch /tmp/install-finished;'
  kubectl -n thingsboard delete pod tb-db-setup
  kubectl -n thingsboard create configmap tb-installed --from-literal=version=4.3.1.9
fi

log "Deploy do tb-node"
kubectl apply -f "${RENDERED}"
rm -f "${RENDERED}"
kubectl -n thingsboard rollout status statefulset/tb-node --timeout=15m

cat <<'EOF'

==> ThingsBoard no ar (só interno). AGORA, antes de expor na internet:
  1. kubectl -n thingsboard port-forward svc/tb-node 8080:8080
  2. Abra http://localhost:8080 (no Cloud Shell: Web Preview, porta 8080)
  3. Login sysadmin@thingsboard.org / sysadmin  ->  TROQUE A SENHA
  4. Crie o tenant "Mina Demo" e um Tenant Admin com senha forte
Depois: scripts/40-observability.sh e scripts/50-edge.sh
EOF
