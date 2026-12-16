#!/usr/bin/env bash
# B5: kube-prometheus-stack, Loki, Alloy, postgres-exporter, blackbox, alvos, regras e dashboard.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

DB_PRIVATE_IP="$(tf_out db_private_ip)"

log "Repositórios Helm"
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update
helm repo add grafana-community https://grafana-community.github.io/helm-charts --force-update # Loki (desde 03/2026)
helm repo add grafana https://grafana.github.io/helm-charts --force-update                     # Alloy
helm repo update

log "kube-prometheus-stack"
helm upgrade --install kps prometheus-community/kube-prometheus-stack -n monitoring \
  $(ver_flag "${KPS_VERSION}") -f observability/kps-values.yaml --wait --timeout 15m

log "Loki (monolítico) e Alloy"
helm upgrade --install loki grafana-community/loki -n logging \
  $(ver_flag "${LOKI_VERSION}") -f observability/loki-values.yaml --wait --timeout 10m
helm upgrade --install alloy grafana/alloy -n logging \
  $(ver_flag "${ALLOY_VERSION}") -f observability/alloy-values.yaml --wait

log "Exporters"
helm upgrade --install pg-exporter prometheus-community/prometheus-postgres-exporter -n monitoring \
  $(ver_flag "${PGEXP_VERSION}") -f observability/pg-exporter-values.yaml \
  --set config.datasource.host="${DB_PRIVATE_IP}" --wait
helm upgrade --install blackbox prometheus-community/prometheus-blackbox-exporter -n monitoring \
  $(ver_flag "${BLACKBOX_VERSION}") -f observability/blackbox-values.yaml --wait

log "ServiceMonitors, regras e dashboard"
kubectl apply -f observability/servicemonitors.yaml
envsubst '${RUNBOOK_URL}' < observability/rules.yaml | kubectl apply -f -
kubectl apply -k observability/dashboards

log "Serviço do Loki (o Alloy envia para loki:3100):"
kubectl -n logging get svc
helm list -A

cat <<'EOF'

==> Grafana: kubectl -n monitoring port-forward svc/kps-grafana 3000:80
    Senha: kubectl -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-password}' | base64 -d
==> Prometheus: kubectl -n monitoring port-forward svc/kps-prometheus 9090:9090  (Status > Targets)
EOF
