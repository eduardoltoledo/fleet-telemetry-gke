#!/usr/bin/env bash
# Atalhos para a apresentação. Uso: scripts/demo.sh <comando>
set -euo pipefail
cd "$(dirname "$0")/.."

case "${1:-help}" in
  grafana)    kubectl -n monitoring port-forward svc/kps-grafana 3000:80 ;;
  prometheus) kubectl -n monitoring port-forward svc/kps-prometheus 9090:9090 ;;
  alerts)     kubectl -n monitoring port-forward svc/kps-alertmanager 9093:9093 ;;
  status)     kubectl get pods -A -o wide | grep -Ev 'kube-system|gke-|gmp-' ;;
  kill-tb)    # Teste de falha: ThingsBoardDown/UIProbeFailing disparam em ~2 min e resolvem sozinhos.
              kubectl -n thingsboard delete pod tb-node-0 ;;
  stop-sim)   # Teste de falha: TelemetryIngestionStopped em ~5 min.
              kubectl -n thingsboard scale deploy/fleet-simulator --replicas=0 ;;
  start-sim)  kubectl -n thingsboard scale deploy/fleet-simulator --replicas=1 ;;
  restart-scenarios) # Reinicia o relógio dos cenários (superaquecimento em 5 min).
              kubectl -n thingsboard rollout restart deploy/fleet-simulator ;;
  actuator)   D="$(kubectl -n thingsboard get managedcertificate tb-cert -o jsonpath='{.spec.domains[0]}')"
              curl -s -o /dev/null -w "/actuator/prometheus pela internet: HTTP %{http_code}\n" "https://${D}/actuator/prometheus" ;;
  *) echo "uso: $0 grafana|prometheus|alerts|status|kill-tb|stop-sim|start-sim|restart-scenarios|actuator" ;;
esac
