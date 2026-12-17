# fleet-telemetry-gke

ThingsBoard CE rodando no GKE para receber telemetria de uma frota de caminhões fora de estrada, com Prometheus, Grafana, Loki e Alloy observando a aplicação. Infra em Terraform, app em Kustomize, observabilidade em Helm.

UI: https://136-81-129-231.sslip.io (usuário de leitura enviado à parte)

## 1. Aplicação e problema

Numa mina, equipamento parado ou com defeito custa caro, e quem opera precisa saber em tempo real onde está cada caminhão e se algo saiu do normal. Escolhi o [ThingsBoard](https://thingsboard.io) (CE 4.3.1.9, linha LTS) porque ele resolve exatamente isso: recebe telemetria por MQTT/HTTP, guarda as séries, monta dashboards e dispara alarmes por regra.

Como não tenho caminhões, escrevi um [simulador](simulator/) com 20 deles fazendo o ciclo cava → britador → cava. A cada 5 s cada um manda posição, velocidade, carga, temperatura do motor, nível de combustível e vibração. Três falhas acontecem em horários conhecidos, para dar para mostrar os alarmes:

| Caminhão | Falha | Alarme no ThingsBoard |
| --- | --- | --- |
| CAM-07 | motor esquentando | superaquecimento (> 105 °C por 30 s) |
| CAM-12 | combustível caindo com o caminhão parado | queda anômala de combustível (vazamento ou retirada) |
| CAM-03 | para de transmitir | equipamento sem sinal (inativo > 60 s) |

## 2. Arquitetura

```mermaid
flowchart LR
  user([navegador]) -->|HTTPS| lb[HTTPS LB<br/>Cloud Armor]
  lb -->|8080| tbn
  subgraph gke[GKE zonal, nós privados]
    subgraph tb[ns thingsboard]
      sim[simulador<br/>20 caminhões] -->|MQTT 1883| tbn[tb-node 4.3.1.9]
    end
    subgraph mon[ns monitoring]
      prom[Prometheus<br/>Alertmanager] -->|scrape| tbn
      graf[Grafana] --> prom
      bb[blackbox]
      pge[pg-exporter]
    end
    subgraph log[ns logging]
      alloy[Alloy] --> loki[Loki]
    end
    graf --> loki
  end
  tbn -->|JDBC TLS| sql[(Cloud SQL<br/>PostgreSQL 16)]
  sm[Secret Manager] -.-> tbn
  gke --> nat[Cloud NAT]
```

- Telemetria: simulador → MQTT 1883 (só dentro do cluster) → ThingsBoard → Cloud SQL.
- Usuário: HTTPS LB com Cloud Armor → `tb-node:8080`. É a única coisa exposta.
- Métricas: Prometheus coleta ThingsBoard, simulador, exporters e Kubernetes; regras no Alertmanager.
- Logs: Alloy lê os logs dos pods pela API do Kubernetes e manda para o Loki.

## 3. Decisões técnicas

As principais estão abaixo; o raciocínio completo, com alternativas, está em [docs/decisions.md](docs/decisions.md).

- **ThingsBoard monolito com fila em memória.** Cabe no prazo e num pod. O custo é que um restart perde as mensagens em trânsito e não há HA. Em produção iria para microserviços com Kafka.
- **GKE Standard zonal com 2 × e2-standard-4.** A taxa do cluster zonal entra no free tier, e preciso controlar recursos da JVM e rodar DaemonSet de observabilidade. Os 8 vCPU batem no limite do free trial, então desliguei o surge nos upgrades.
- **Nós privados + Cloud NAT**, control plane restrito por IP.
- **Cloud SQL com IP privado** em vez de Postgres no cluster: backup, PITR e patch gerenciados, e é o que o guia oficial do ThingsBoard usa.
- **MQTT só interno.** O simulador está no cluster; device externo pediria MQTTS na 8883.
- **GKE Ingress + Cloud Armor** em vez de controller próprio (o ingress-nginx foi descontinuado em 2026).
- **Terraform para GCP, Kustomize para o ThingsBoard, Helm para observabilidade.** O ThingsBoard parte da cópia dos manifests oficiais (`base/`), e todas as mudanças ficam em patches (`overlays/gke/`), então dá para ver exatamente o que mudei.

## 4. O que é monitorado

Separei em duas camadas, porque são públicos diferentes:

- **Negócio, no ThingsBoard:** superaquecimento, combustível e sem sinal, no dashboard "Frota - visão operacional". Quem reage é a operação da mina. Regras e dashboard exportados em [`thingsboard/`](thingsboard/).
- **Plataforma, no Prometheus/Loki:** se o serviço está no ar, se a telemetria está entrando e se há recurso. Quem reage é infra.

| Pergunta | Sinal | Alerta |
| --- | --- | --- |
| O usuário consegue acessar? | blackbox fazendo HTTPS pelo LB | `UIProbeFailing` |
| A aplicação está de pé? | `up` do `/actuator/prometheus` | `ThingsBoardDown` |
| O MQTT aceita conexão? | blackbox TCP na 1883 | `MqttEndpointDown` |
| A telemetria está entrando? | publicado pelo simulador × `ruleEngine_producer_total` | `TelemetryIngestionStopped`, `IngestionGap`, `TelemetryPublishErrors` |
| O processamento falha? | `ruleEngine_Main_total{statsName="failedMsgs"}` | `RuleEngineFailures` |
| A API responde bem? | `http_server_requests_seconds` | `HttpErrorRateHigh` |
| Tem memória? | heap e GC da JVM, CPU e memória do pod | `JvmHeapHigh` |
| O banco está ok? | `pg_up`, conexões, pool HikariCP | `PostgresDown`, `PostgresConnectionsHigh` |
| Algo reiniciando? | `kube_pod_container_status_restarts_total` | `PodRestarting` |
| O que deu erro? | logs no Loki por namespace, app e nível | painel de erros |

Cada alerta aponta para o [runbook](docs/runbook.md). O dashboard da plataforma está em [observability/dashboards](observability/dashboards/).

Os alertas aparecem no Alertmanager e no Grafana, mas não liguei notificação: Slack, e-mail ou PagerDuty exigiriam credenciais de um canal real, e não quis colocar um canal de mentira. Em produção a rota seria por severidade (`critical` para o plantão, `warning` para o canal do time), com agrupamento por alerta e silêncio durante manutenção. O `Watchdog` fica sempre ativo de propósito: se ele parar de chegar, é o próprio monitoramento que caiu.

**Teste de falha (17/12, 14:55 a 14:59 UTC).** O tb-node ficou fora por alguns minutos durante uma mudança de configuração. Dispararam `ThingsBoardDown`, `UIProbeFailing`, `MqttEndpointDown`, `TelemetryIngestionStopped`, `TelemetryPublishErrors` e `PodRestarting`. Quando o pod voltou (63 s para subir), os 20 caminhões reconectaram sozinhos e os alertas resolveram. A conferência de ponta a ponta fecha: com o sistema estável, o simulador publica 3,9 msg/s e o ThingsBoard processa 3,9 msg/s.

![Publicado pelo simulador e processado pelo ThingsBoard nas últimas 6 h, com a queda do teste de falha às 14:55 UTC](docs/evidence/prometheus-ingestao-ponta-a-ponta.jpg)

**Alarmes de negócio (17/12, ciclo das 18:50 UTC).** Os três cenários dispararam nos caminhões esperados: superaquecimento do CAM-07 cerca de 80 s depois do início da falha (o motor leva ~50 s para passar de 105 °C, mais os 30 s da regra), queda de combustível do CAM-12 em ~70 s e sem sinal do CAM-03 em 60 s. A primeira versão da regra de combustível gerou alarme falso ao reiniciar o simulador (cada caminhão volta com nível aleatório); corrigi ignorando saltos de uma leitura só. Detalhes em [`thingsboard/README.md`](thingsboard/README.md).

![Dashboard com os três alarmes ativos](docs/evidence/thingsboard-alarmes-cenarios.jpg)

## 5. Segurança

| Camada | O que fiz |
| --- | --- |
| Rede | Nós sem IP público, control plane só para IPs autorizados, Cloud SQL sem IP público, NAT só de saída |
| Borda | Só a 443 aberta (80 redireciona), certificado gerenciado, TLS 1.2+, HSTS, Cloud Armor bloqueando `/actuator` (testei variações de maiúscula, encoding e `../`) e limitando o login a 10 tentativas por minuto por IP, MQTT não exposto |
| Dentro do cluster | NetworkPolicy com bloqueio por padrão no namespace da aplicação e liberações explícitas |
| Identidade | SA dos nós com 4 papéis mínimos, Workload Identity, nenhuma chave JSON |
| Segredos | Senha do banco gerada no Secret Manager e passada ao Terraform como write-only (não vai para o state); nada no git |
| Aplicação | Instalada sem dados de demo; senha do sysadmin trocada antes de publicar; avaliador entra como usuário de customer, sem permissão de alterar regras ou dashboards |
| Pods | Pod Security `restricted`, não-root, `drop ALL`, seccomp, rootfs somente leitura, requests e limits |
| Banco | TLS obrigatório no Cloud SQL, JDBC com `sslmode=require` |
| CI | Trivy em Terraform, manifests renderizados e imagens; gitleaks no histórico; Actions fixadas por SHA |

Riscos que aceitei e o resultado do Trivy estão em [docs/security.md](docs/security.md).

## Como subir

Pensado para o Cloud Shell, que já tem gcloud, terraform, kubectl e helm.

```bash
gcloud config set project <PROJECT_ID>
scripts/00-bootstrap-project.sh   # APIs, bucket do state, senha no Secret Manager
scripts/10-infra.sh               # Terraform
scripts/20-cluster-base.sh        # namespaces e secrets
scripts/30-thingsboard.sh         # schema + tb-node; depois troque a senha do sysadmin
scripts/40-observability.sh       # Prometheus, Grafana, Loki, Alloy, exporters, alertas
scripts/50-edge.sh                # HTTPS público
scripts/55-image.sh               # imagem do simulador (Cloud Build)
scripts/60-simulator.sh           # 20 caminhões, regras de alarme e dashboard do ThingsBoard
scripts/90-destroy.sh             # derruba tudo e lista sobras
```

`scripts/demo.sh` tem os atalhos da apresentação (port-forward do Grafana, derrubar o pod, parar o simulador).

## Custo

Com tudo ligado fica em torno de US$ 0,5 a 0,8 por hora, coberto pelos créditos do free trial. O orçamento com alerta foi criado antes de qualquer recurso. Detalhes em [docs/cost.md](docs/cost.md).

## O que eu faria para produção

ThingsBoard em microserviços com Kafka e transporte MQTT escalando por HPA; banco de séries temporais (Timescale ou Cassandra); cluster regional; MQTTS para devices de verdade; ThingsBoard Edge na mina, onde a conexão cai; External Secrets com Workload Identity no lugar do script de secrets; SSO com MFA no ThingsBoard e no Grafana; alertas por SLO; teste de restore do backup; GitOps com Argo CD.
