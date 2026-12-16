# Custos

Estimativa aproximada com tudo ligado: **US$ 0,5–0,8/h** (≈ US$ 12–20/dia), coberta pelos créditos do free trial. Valores de referência; confira na calculadora do GCP e na fatura (filtro `labels.project=fleet-telemetry-test`).

| Recurso | Configuração | Observação |
| --- | --- | --- |
| Taxa do cluster GKE | zonal | Coberta pelo free tier de US$ 74,40/mês |
| Nós | 2× e2-standard-4 sob demanda | Maior custo; Spot descartado para não perder nó na demo |
| Cloud SQL | 2 vCPU / 7,5 GB, zonal, 20 GB SSD | Segundo maior custo |
| Load balancer | 1 regra global + tráfego | |
| Cloud NAT | 1 gateway + GB processado | |
| Discos | 2× 50 GB + PVCs de 10 GB | PVCs ficam cobrando se o cluster for apagado sem apagá-los |
| Cloud Armor | 1 política, 2 regras | Mensal, proporcional |

## Controles

- Orçamento com alertas em 50/90/100% criado antes de qualquer recurso.
- Labels em todos os recursos.
- Logs: o Cloud Logging coleta sistema e workloads dentro da cota gratuita; o Loki guarda o detalhe da aplicação.

## Pausar entre sessões

```bash
gcloud container clusters resize fleet-gke --node-pool main --num-nodes 0 --zone southamerica-east1-a
gcloud sql instances patch fleet-pg --activation-policy NEVER
# religar: --num-nodes 2 e --activation-policy ALWAYS (o ThingsBoard leva alguns minutos)
```

## Destruir

`scripts/90-destroy.sh`: remove primeiro o Ingress e os PVCs (recursos que o Kubernetes cria e o Terraform não conhece), depois roda `terraform destroy` e lista as sobras.
