#!/usr/bin/env bash
# Publica a UI em HTTPS. Só depois de trocar a senha do sysadmin.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

read -r -p "Já trocou a senha do sysadmin? [s/N] " ok
[[ "${ok}" =~ ^[sS]$ ]] || { echo "Troque a senha antes de expor."; exit 1; }

export TB_IP_NAME="$(tf_out tb_ip_name)"
export TB_SSL_POLICY="$(tf_out ssl_policy_name)"
TB_IP="$(tf_out tb_ip_address)"
# Sem domínio próprio: nome público que resolve para o IP (ex.: 34-95-1-2.sslip.io).
export TB_DOMAIN="${TB_DOMAIN:-${TB_IP//./-}.sslip.io}"

log "Ingress + certificado gerenciado para ${TB_DOMAIN}"
envsubst '${TB_DOMAIN} ${TB_IP_NAME} ${TB_SSL_POLICY}' < k8s/thingsboard/edge/ingress.yaml | kubectl apply -f -

log "Probes do blackbox"
envsubst '${TB_DOMAIN}' < observability/probes.yaml | kubectl apply -f -

cat <<EOF

==> O LB leva ~5-10 min; o certificado pode levar mais (status Provisioning -> Active):
    kubectl -n thingsboard describe managedcertificate tb-cert
==> Testes de aceite:
    curl -sI https://${TB_DOMAIN}/login | head -1                                   # 200
    curl -s -o /dev/null -w '%{http_code}\n' https://${TB_DOMAIN}/actuator/prometheus  # 403
    curl -sI http://${TB_DOMAIN}/login | head -1                                    # 301
EOF
