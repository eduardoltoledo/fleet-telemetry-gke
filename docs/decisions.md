# Registro de decisões

Formato: contexto → decisão → alternativas → consequências. Prazo total: 2,5 dias, em paralelo ao trabalho.

### D01 — ThingsBoard CE 4.3.1.9, modo monolito
- **Contexto:** o enunciado pede uma aplicação open source observada, coerente com o negócio (software de gestão de mina).
- **Decisão:** ThingsBoard CE 4.3.1.9 (linha 4.3, Active LTS), monolito, fila em memória, PostgreSQL.
- **Alternativas:** microserviços com Kafka; Traccar (plano B, rastreamento GPS).
- **Consequências:** + cabe no prazo, um pod; − uma réplica, mensagens em trânsito podem se perder num restart.

### D02 — Região southamerica-east1 (São Paulo)
- **Decisão:** cluster e banco em `southamerica-east1-a`.
- **Por quê:** latência para operações no Brasil e LGPD. **Custo:** um pouco maior que `us-central1`, irrelevante em 3 dias.

### D03 — GKE Standard zonal, 2× e2-standard-4
- **Por quê:** o free tier cobre a taxa de um cluster zonal; preciso de controle de recursos para a JVM e de DaemonSets de observabilidade. 8 vCPU é exatamente o teto de cores do free trial, por isso `max_surge = 0` nos upgrades.
- **Alternativas:** Autopilot (menos controle); regional (SLA maior, custo e cores acima do teto).
- **Consequências:** control plane com SLA zonal; sem folga de CPU para upgrade com surge. Upgrades congelados até o fim da demo (maintenance exclusion).

### D04 — Nós privados, endpoint público restrito, Cloud NAT
- **Decisão:** nós sem IP público; control plane público só para o IP de quem opera (o do Cloud Shell, atualizado pelo script).
- **Alternativa:** endpoint privado + bastion/IAP, mais seguro e mais lento de montar.

### D05 — Dataplane V2
- Aplica NetworkPolicy nativamente (eBPF), sem add-on. Sem kube-proxy: desabilitado no kube-prometheus-stack.

### D06 — Cloud SQL PostgreSQL 16 em vez de Postgres no cluster
- **Decisão:** edição Enterprise, `db-custom-2-7680` (mínimo do guia oficial), zonal, IP privado, backup diário e PITR, JDBC com `sslmode=require`.
- **Alternativas:** StatefulSet no cluster; operador CloudNativePG.
- **Consequências:** + backup, patch e isolamento gerenciados; − custo fixo, peering de rede.

### D07 — Segredos: Secret Manager → Secret k8s por script
- A senha é gerada no bootstrap e nunca exibida. No Terraform ela é **write-only** (`password_wo`, provider ≥ 7), então não vai para o state.
- **Evolução:** External Secrets Operator com Workload Identity, para eliminar o script.

### D08 — Identidade
- SA de nó dedicada com `logging.logWriter`, `monitoring.metricWriter`, `monitoring.viewer` e `stackdriver.resourceMetadata.writer`. Workload Identity habilitado (`GKE_METADATA`): pods não usam a identidade do nó. Nenhuma chave JSON.

### D09 — Exposição: GKE Ingress + certificado gerenciado + Cloud Armor
- **Por quê:** nativo, sem controller extra; o ingress-nginx foi aposentado em 03/2026. O Cloud Armor nega `/actuator*` porque o endpoint de métricas do ThingsBoard não tem autenticação e fica na mesma porta da UI. `BackendConfig` com timeout de 3600 s para os WebSockets da UI.
- **Sem domínio próprio:** hostname `<ip>.sslip.io`. **Evolução:** Gateway API.

### D10 — MQTT apenas interno
- O simulador roda no cluster e usa o Service ClusterIP `tb-mqtt:1883`. Devices reais exigiriam a 8883 com TLS atrás de um LoadBalancer.

### D11 — Métricas: kube-prometheus-stack
- ServiceMonitors para ThingsBoard e simulador, postgres-exporter, blackbox (HTTPS e TCP), regras como `PrometheusRule`. Retenção de 2 dias. Alvos do control plane gerenciado desabilitados.
- **Alternativa:** Managed Service for Prometheus (bom para produção, menos portável na demo).

### D12 — Logs: Loki monolítico + Alloy
- O chart OSS do Loki mudou para `grafana-community` em 03/2026 (`deploymentMode: Monolithic`). Filesystem, 1 réplica, 48 h, caches memcached desligados.
- O Alloy roda como Deployment e lê logs pela API do Kubernetes (`loki.source.kubernetes`): sem hostPath, sem duplicar linhas.

### D13 — Traces fora do escopo
- O ThingsBoard não traz instrumentação OpenTelemetry pronta; o custo é alto no prazo. **Evolução:** agente OTel Java + Tempo.

### D14 — Ferramentas de entrega
- Terraform para GCP; Kustomize para o ThingsBoard (base = cópia do oficial, overlay = patches); Helm com values versionados para observabilidade; scripts numerados para o Cloud Shell.

### D15 — State do Terraform
- Bucket GCS com versionamento e public access prevention; nome fora do repo (`backend.hcl` ignorado).

### D16 — Imagem do simulador: Cloud Build → Artifact Registry
- Build feito dentro do GCP (`gcloud builds submit simulator`), imagem no Artifact Registry regional `fleet` (southamerica-east1). A SA dos nós tem `artifactregistry.reader` **só nesse repositório**, não no projeto.
- O caminho da imagem (que contém o ID do projeto) entra só em tempo de deploy, via `SIM_IMAGE`; nada versionado.
- O CI no GitHub Actions continua buildando e escaneando a mesma imagem (Trivy) a cada push.

### D17 — Pod Security Standards
- `restricted` em `thingsboard` (patches de securityContext nos manifests oficiais); `privileged` em `monitoring` (node-exporter usa host); `baseline` em `logging`.

## Versões fixadas

| Componente | Versão |
| --- | --- |
| ThingsBoard (`thingsboard/tb-node`) | 4.3.1.9 |
| Helm | 3.22.2 |
| Terraform / provider google | ≥ 1.11 / ~> 7.0 (lock file versionado) |
| kube-prometheus-stack | 96.4.0 (operator v0.95.2) |
| Loki (grafana-community) | 22.1.1 (Loki 3.7.11) |
| Alloy | 1.17.0 (Alloy v1.23.0) |
| prometheus-postgres-exporter | 8.4.0 (v0.21.1) |
| prometheus-blackbox-exporter | 12.1.1 (v0.30.0) |
