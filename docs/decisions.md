# Decisões

Registro curto do que escolhi, por quê e o que ficou de fora. O prazo era de dois dias e meio, conciliando com o trabalho.

## Aplicação

**ThingsBoard CE 4.3.1.9 em modo monolito.** É a linha LTS atual e o problema (telemetria de equipamento, alarme e dashboard) é o mesmo de uma operação de mina. O monolito com fila em memória sobe em um pod; a versão em microserviços com Kafka custaria horas de setup sem mudar o que eu queria mostrar. O preço: uma réplica só, e um restart perde o que estava na fila. O plano B era o Traccar (rastreamento GPS), que não foi preciso.

**Regras de negócio como calculated fields.** No ThingsBoard 4.3 os alarmes saíram do perfil do device e viraram calculated fields do tipo ALARM. Uso três (superaquecimento, combustível, sem sinal) e um SCRIPT que calcula a perda de combustível em 2 min. Ficam exportadas em `thingsboard/` e o `provision.py` aplica de novo num ambiente zerado, com teste no CI conferindo que cada regra usa uma chave que o simulador envia. A regra de combustível começou ingênua (primeira menos última leitura da janela) e deu alarme falso quando o simulador reiniciou; a versão atual soma só quedas pequenas entre leituras seguidas.

**Simulador próprio em Python.** Eu precisava de dados que contassem uma história (ciclo de carga, falhas em horário conhecido) e de uma medida de ponta a ponta: o simulador expõe quanto publicou e o ThingsBoard quanto processou.

## Infraestrutura

**Região `southamerica-east1`.** Latência para operação no Brasil e LGPD. Sai um pouco mais caro que `us-central1`, irrelevante para poucos dias.

**GKE Standard, zonal, 2 × e2-standard-4.** A taxa do cluster zonal entra no free tier. Autopilot tiraria trabalho, mas eu queria controlar os recursos da JVM e rodar o node-exporter. O free trial limita a 8 vCPU simultâneas, por isso `max_surge = 0` nos upgrades e uma janela sem upgrade automático durante a demo.

**Nós privados, endpoint do control plane público mas restrito por IP, Cloud NAT para saída.** Endpoint privado com bastion seria mais seguro; ficou como evolução por tempo.

**Dataplane V2.** Aplica NetworkPolicy sem add-on. Como não tem kube-proxy, desliguei esse alvo no Prometheus.

**Cloud SQL PostgreSQL 16, IP privado, TLS obrigatório.** Backup diário, PITR e patch gerenciados. `db-custom-2-7680` é o mínimo que o guia oficial recomenda. Postgres dentro do cluster seria mais barato, mas eu passaria a cuidar de backup e disco.

**Artifact Registry + Cloud Build para a imagem do simulador.** O build acontece no próprio projeto e a SA dos nós tem leitura só nesse repositório. O caminho da imagem (que tem o ID do projeto) só aparece na hora do deploy.

## Segurança

**Segredos.** A senha do banco é gerada direto no Secret Manager e entra no Terraform como atributo write-only (`password_wo`), então não fica no state. Os Secrets do Kubernetes são criados por script a partir do Secret Manager. O próximo passo seria External Secrets com Workload Identity, para tirar o script do caminho.

**Identidade.** SA dedicada para os nós com 4 papéis (logs, métricas, metadata). Workload Identity ligado, então pod não usa a identidade do nó. Nenhuma chave JSON.

**Borda.** GKE Ingress com certificado gerenciado, TLS 1.2+ e HSTS. O endpoint de métricas do ThingsBoard (`/actuator/prometheus`) não tem autenticação e fica na mesma porta da UI, por isso o Cloud Armor nega `/actuator` na borda. Sem domínio próprio, usei `<ip>.sslip.io`; o certificado gerenciado aceitou. O ingress-nginx foi descontinuado em 2026, então nem considerei.

**MQTT só interno.** O simulador fala com um Service ClusterIP. Devices de verdade precisariam da 8883 com TLS atrás de um LoadBalancer.

**Pod Security.** `restricted` no namespace da aplicação, com rootfs somente leitura no tb-node. Para isso montei `/tmp` e `/home/thingsboard` como emptyDir: a versão 4.3 grava um RocksDB local nesse diretório, coisa que só apareceu testando. `monitoring` fica `privileged` porque o node-exporter precisa do host; `logging` fica `baseline`.

**NetworkPolicy.** Bloqueio por padrão no namespace `thingsboard`, liberando o LB do Google, o namespace de monitoring, o simulador, DNS e o Cloud SQL. O DNS ficou liberado na porta 53 para qualquer destino: restringir pelos pods do kube-dns bloqueou a resolução no Dataplane V2.

## Observabilidade

**kube-prometheus-stack.** Padrão de mercado, e ServiceMonitor, Probe e PrometheusRule viram código. Retenção de 2 dias, que é o que o teste precisa. Os alvos do control plane, que o GKE gerencia, ficaram desligados.

**Loki monolítico + Alloy.** O chart do Loki mudou para o repositório `grafana-community` em 2026 (`deploymentMode: Monolithic`). Filesystem, uma réplica, 48 h, caches desligados (o chart reserva GBs por padrão). O Alloy roda como Deployment lendo os logs pela API do Kubernetes: não precisa de hostPath e não duplica linhas.

**Sem tracing.** O ThingsBoard não vem instrumentado com OpenTelemetry e não dava tempo de colocar o agente Java direito.

**Latência sem percentil.** O Spring do ThingsBoard não publica histograma por padrão, então o painel mostra média e máxima, mais o tempo do probe externo.

## Entrega

Terraform para o GCP, Kustomize para o ThingsBoard (base = cópia do oficial, overlay = meus patches), Helm com values versionados para observabilidade, scripts numerados para rodar em sequência. O state do Terraform fica num bucket versionado cujo nome não vai para o repositório.

## Versões

| Componente | Versão |
| --- | --- |
| ThingsBoard (`thingsboard/tb-node`) | 4.3.1.9 |
| GKE | 1.36 (canal REGULAR) |
| Terraform / provider google | 1.11.4 / 7.46.2 (lock file versionado) |
| Helm | 3.22.2 |
| kube-prometheus-stack | 96.4.0 |
| Loki (grafana-community) | 22.1.1 (Loki 3.7.11) |
| Alloy | 1.17.0 |
| prometheus-postgres-exporter | 8.4.0 |
| prometheus-blackbox-exporter | 12.1.1 |
