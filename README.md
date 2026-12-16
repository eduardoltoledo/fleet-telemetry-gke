# Telemetria de frota de mina no GKE: ThingsBoard + observabilidade

Plataforma open source de IoT (**ThingsBoard CE 4.3.1.9**) rodando num cluster **GKE** criado com Terraform, recebendo telemetria de 20 caminhões fora de estrada simulados. A observabilidade cobre duas camadas: os alarmes do negócio no ThingsBoard e a saúde da plataforma com Prometheus, Grafana, Loki e Alloy.

> **UI:** `https://<ip>.sslip.io` (acesso de leitura enviado em canal privado) · **Evidências:** [`docs/evidence/`](docs/evidence/) · **Decisões:** [`docs/decisions.md`](docs/decisions.md)

---

## 1. Qual aplicação e que problema ela resolve

Uma operação de mina precisa saber, em tempo real, **onde está e como está cada equipamento**. Parada não planejada, motor superaquecido e perda de combustível custam caro. O **ThingsBoard** coleta telemetria por MQTT/HTTP, guarda séries temporais, mostra dashboards e dispara alarmes por regra.

Cenário implementado:

| Sinal (por caminhão, a cada 5 s) | Alarme de negócio |
| --- | --- |
| `engine_temp_c` | **Superaquecimento**: acima de 105 °C por 30 s |
| `fuel_pct`, `speed_kmh` | **Queda anômala de combustível**: queda rápida com o caminhão parado (vazamento ou retirada indevida) |
| sessão MQTT / última telemetria | **Equipamento sem sinal**: inativo por mais de 60 s |
| `lat`, `lon`, `payload_t`, `vibration_mm_s` | Mapa da frota, ciclo de carga e base para manutenção preditiva |

O [simulador](simulator/) reproduz o ciclo cava → britador → cava e injeta essas três falhas em horários conhecidos, o que permite demonstrar os alarmes de forma repetível.

## 2. Arquitetura

```mermaid
flowchart LR
  user([Avaliador]) -->|HTTPS| lb[HTTPS LB / GKE Ingress<br/>cert. gerenciado + Cloud Armor]
  subgraph gke[GKE zonal · nós privados · Dataplane V2]
    subgraph tb[ns thingsboard · PSS restricted]
      sim[simulador<br/>20 caminhões] -->|MQTT 1883| tbn[tb-node 4.3.1.9<br/>monolito]
    end
    subgraph mon[ns monitoring]
      prom[Prometheus + Alertmanager] -->|scrape /actuator/prometheus| tbn
      graf[Grafana] --> prom
      bb[blackbox] & pge[pg-exporter]
    end
    subgraph log[ns logging]
      alloy[Alloy] --> loki[Loki]
    end
    graf --> loki
  end
  lb -->|:8080| tbn
  tbn -->|JDBC TLS| sql[(Cloud SQL PG 16<br/>IP privado)]
  sm[Secret Manager] -.senha.-> tbn
  gke -->|saída| nat[Cloud NAT]
```

| Fluxo | Caminho |
| --- | --- |
| Telemetria | simulador → MQTT 1883 (só interno) → ThingsBoard → Cloud SQL |
| Usuário | navegador → HTTPS LB (Cloud Armor) → `tb-node:8080` |
| Métricas | Prometheus raspa ThingsBoard, simulador, exporters e Kubernetes → Alertmanager |
| Logs | Alloy lê o stdout dos pods pela API do Kubernetes → Loki ← Grafana |

## 3. Decisões técnicas

As principais estão abaixo. Todas, com alternativas e consequências, ficam em [`docs/decisions.md`](docs/decisions.md).

| Decisão | Por quê |
| --- | --- |
| ThingsBoard **monolito**, fila em memória | Cabe no prazo; o caminho de produção (Kafka + microserviços) está documentado |
| GKE **Standard zonal**, 2× e2-standard-4 | Free tier cobre a taxa do cluster; 8 vCPU é o teto do free trial |
| **Nós privados** + Cloud NAT + control plane restrito por IP | Nenhum nó exposto à internet |
| **Cloud SQL** com IP privado | Backup, patch e PITR gerenciados; é o que o guia oficial usa |
| **MQTT só interno** | O simulador roda no cluster; MQTTS público fica para quando houver devices externos |
| **GKE Ingress** + Cloud Armor | Nativo; o ingress-nginx foi aposentado em 03/2026 |
| kube-prometheus-stack + **Loki/Alloy** | Padrão de mercado, regras e dashboards como código |
| Terraform (infra) + Kustomize (app) + Helm (observabilidade) | Ciclos de vida separados; o diff com o manifesto oficial fica explícito nos patches |

**Trade-offs aceitos:** uma réplica e fila em memória (mensagens em trânsito podem se perder num restart), Prometheus local com retenção de 2 dias e Grafana sem SSO.

## 4. O que foi monitorado

**Duas camadas, dois públicos:**

- **Negócio (ThingsBoard):** superaquecimento, combustível e sem sinal. Quem age é a operação da mina.
- **Plataforma (Prometheus/Loki):** o serviço está no ar, a ingestão funciona e há recursos. Quem age é o time de infraestrutura.

| Pergunta | Sinal | Alerta |
| --- | --- | --- |
| O usuário consegue acessar? | `probe_success` (blackbox HTTPS pelo LB) | `UIProbeFailing` |
| A aplicação está viva? | `up` do `/actuator/prometheus` | `ThingsBoardDown` |
| A API está saudável? | `http_server_requests_seconds` (5xx, p95) | `HttpErrorRateHigh` |
| A telemetria está entrando? | `sim_messages_sent_total` × `ruleEngine_producer_total` | `TelemetryIngestionStopped`, `TelemetryPublishErrors` |
| O processamento falha? | `ruleEngine_Main_total{statsName="failedMsgs"}` | `RuleEngineFailures` |
| O MQTT aceita conexão? | `probe_success` (TCP 1883) | `MqttEndpointDown` |
| Há memória? | heap da JVM, CPU e memória do pod | `JvmHeapHigh` |
| O banco responde? | `pg_up`, conexões, transações | `PostgresDown`, `PostgresConnectionsHigh` |
| Algo está reiniciando? | `kube_pod_container_status_restarts_total` | `PodRestarting` |
| O que deu erro? | logs no Loki por `namespace`, `app`, `level` | painel de erros |

Cada alerta aponta para o [runbook](docs/runbook.md). Dashboard: [`observability/dashboards/thingsboard-plataforma.json`](observability/dashboards/thingsboard-plataforma.json).

**Teste de falha executado:** _(preencher com horários e prints)_ apagar `tb-node-0` → `ThingsBoardDown` e `UIProbeFailing` disparam → o pod volta → os alertas resolvem.

## 5. Segurança da solução

| Camada | Controle |
| --- | --- |
| Rede | Nós sem IP público; control plane só para IPs autorizados; Cloud SQL sem IP público; Cloud NAT só de saída |
| Borda | Só a 443 é pública (a 80 redireciona); certificado gerenciado; Cloud Armor nega `/actuator*`; MQTT não exposto |
| Leste-oeste | NetworkPolicy *default-deny* em `thingsboard`, com exceções explícitas (LB, monitoring, simulador, DNS, Cloud SQL) |
| Identidade | SA de nó dedicada com 4 papéis mínimos; Workload Identity habilitado; nenhuma chave JSON |
| Segredos | Secret Manager como fonte; senha write-only no Terraform (fora do state); Secrets k8s criados por script; nada no git |
| Aplicação | Instalação sem dados de demo; senha do sysadmin trocada antes da exposição |
| Workload | Pod Security `restricted`; não-root, `drop ALL`, seccomp; requests e limits |
| Dados em trânsito | TLS no navegador; JDBC com `sslmode=require` |
| Supply chain | Tags de imagem fixas; Trivy (IaC e imagens); gitleaks; Actions fixadas por SHA; `GITHUB_TOKEN` com permissões mínimas |
| Nós | Shielded Nodes (secure boot e integridade); upgrades pelo release channel |

Riscos aceitos e triagem do Trivy: [`docs/security.md`](docs/security.md).

## Como reproduzir

Pré-requisitos: projeto GCP com faturamento e **Cloud Shell**, que já tem gcloud, terraform, kubectl e helm.

```bash
git clone https://github.com/eduardoltoledo/fleet-telemetry-gke && cd fleet-telemetry-gke
gcloud config set project <PROJECT_ID>
scripts/00-bootstrap-project.sh   # APIs, bucket do state, senha no Secret Manager
scripts/10-infra.sh               # Terraform: VPC, NAT, GKE, Cloud SQL, IP, Cloud Armor
scripts/20-cluster-base.sh        # namespaces e secrets
scripts/30-thingsboard.sh         # schema + tb-node (depois: trocar senha do sysadmin)
scripts/40-observability.sh       # Prometheus, Grafana, Loki, Alloy, exporters, alertas
scripts/50-edge.sh                # HTTPS público
scripts/60-simulator.sh           # 20 caminhões
scripts/demo.sh                   # atalhos da demo e testes de falha
scripts/90-destroy.sh             # destrói tudo e confere sobras
```

## Custos

Estimativa de US$ 0,5–0,8/h com tudo ligado, coberta pelos créditos do free trial. O orçamento com alertas foi criado antes de qualquer recurso. Detalhes e destruição em [`docs/cost.md`](docs/cost.md).

## Próximos passos para produção

ThingsBoard em microserviços com Kafka e transportes escalando via HPA · banco de séries temporais (Timescale ou Cassandra) · cluster regional · MQTTS para devices externos · ThingsBoard Edge na mina (conectividade intermitente) · External Secrets com Workload Identity · SSO com MFA no ThingsBoard e no Grafana · Gateway API · alertas por SLO (burn rate) · teste periódico de restauração de backup · GitOps (Argo CD).
