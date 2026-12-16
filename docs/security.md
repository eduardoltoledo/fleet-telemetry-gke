# Segurança

Os controles por camada estão no [README](../README.md#5-segurança-da-solução). Aqui ficam o modelo de ameaças resumido, os riscos aceitos e a triagem de vulnerabilidades.

## Superfície exposta

| Porta | Origem | Destino | Proteção |
| --- | --- | --- | --- |
| 443/80 | internet | LB → `tb-node:8080` | TLS gerenciado, redirect, Cloud Armor (`/actuator*` → 403), login do ThingsBoard |
| 443 | IP autorizado | control plane do GKE | master authorized networks + IAM |
| — | — | nós, Cloud SQL, MQTT, Grafana, Prometheus | **sem exposição pública** |

## Riscos aceitos (ambiente de teste)

| Risco | Por que aceito | Como resolver em produção |
| --- | --- | --- |
| `/actuator/prometheus` sem autenticação dentro do cluster | Bloqueado na borda e restrito por NetworkPolicy ao namespace `monitoring` | Porta de management separada ou autenticação no scrape |
| Fila em memória, 1 réplica | Prazo | Kafka + microserviços + HA |
| Exporter do Postgres com o usuário da aplicação | Prazo | Usuário dedicado com `pg_monitor` |
| Grafana e Prometheus sem SSO (acesso por port-forward) | Não expostos | IAP ou SSO OIDC com MFA |
| `monitoring` com Pod Security `privileged` | O node-exporter precisa de acesso ao host | Namespace dedicado só para o node-exporter |
| Control plane com endpoint público (restrito por IP) | Sem bastion no prazo | Endpoint privado + IAP/bastion |
| Imagem do ThingsBoard com CVEs de terceiros | Sem controle sobre a imagem upstream | Acompanhar patches LTS; espelhar no Artifact Registry com scanning contínuo |

## Triagem do Trivy

Política: a imagem **própria** (simulador) bloqueia o pipeline com CVE CRITICAL que tenha correção. Imagens de **terceiros** geram relatório e triagem: o componente está no caminho de execução? Está exposto? Existe patch na linha LTS?

| Imagem | CRITICAL (com correção) | Decisão |
| --- | --- | --- |
| `thingsboard/tb-node:4.3.1.9` | _(preencher com o relatório do CI)_ | |
| `fleet-simulator` | 0 (o pipeline bloqueia) | — |

## Supply chain do CI

Actions fixadas por SHA de commit (em 03/2026 as tags do `trivy-action` foram reescritas por um atacante, CVE-2026-33634); Trivy em versão fixa; `GITHUB_TOKEN` só com `contents: read`, e `packages: write` apenas no job de imagem; gitleaks no histórico completo.
