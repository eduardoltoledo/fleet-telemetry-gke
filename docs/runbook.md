# Runbook dos alertas

Cada seção: o que significa → como diagnosticar → o que fazer. `kubectl` assume o contexto do cluster.

## ThingsBoardDown
O Prometheus não consegue raspar `/actuator/prometheus`.
- `kubectl -n thingsboard get pods` e `kubectl -n thingsboard describe pod tb-node-0` (OOMKilled? Pending?)
- `kubectl -n thingsboard logs tb-node-0 --previous | tail -50`
- A JVM leva alguns minutos para ficar pronta; a liveness tem `initialDelaySeconds: 460`.
- OOMKilled: aumente o limit de memória em `patch-statefulset.yaml`. Erro de banco: veja PostgresDown.

## UIProbeFailing
A UI não responde 200 pelo load balancer.
- Se `ThingsBoardDown` também está ativo, a causa é o pod.
- `kubectl -n thingsboard describe ingress tb-https` (backends UNHEALTHY?) e `describe managedcertificate tb-cert`.
- Health check do LB em `/login:8080`: confira a NetworkPolicy `tb-node-ingress` (faixas 35.191.0.0/16 e 130.211.0.0/22).

## MqttEndpointDown
A porta 1883 não aceita TCP.
- `kubectl -n thingsboard get endpoints tb-mqtt` (vazio = pod não Ready).
- Logs do tb-node filtrando `mqtt` no Loki.

## HttpErrorRateHigh
Mais de 5% de respostas 5xx.
- No Loki: `{namespace="thingsboard", level="ERROR"}`.
- Correlacione com `pg_up` e com o heap da JVM.

## TelemetryIngestionStopped
Nenhuma mensagem publicada com sucesso em 5 min.
- `kubectl -n thingsboard get deploy fleet-simulator` (escalado para 0?) e `logs deploy/fleet-simulator`.
- Se o simulador está ok, o problema é o broker: veja MqttEndpointDown e ThingsBoardDown.

## TelemetryPublishErrors
Mais de 10% das publicações falhando.
- Logs do simulador ("conexão recusada" indica token inválido; rode `scripts/60-simulator.sh` de novo).

## IngestionGap
O ThingsBoard está processando menos do que o simulador publica (perda ou atraso).
- Compare as duas curvas no painel de ingestão.
- Logs do tb-node com `WARN`/`ERROR` de transporte; heap e GC no painel da JVM.
- Fila em memória: um restart do tb-node perde o que estava em trânsito.

## RuleEngineFailures
O rule engine do ThingsBoard está falhando mensagens.
- No Loki: `{app="tb-node"} |= "RuleEngine"`.
- Regras de alarme ficam como calculated fields do perfil "Caminhao fora de estrada"; o evento de debug de cada uma (`GET /api/calculatedField/{id}/debug`) mostra o erro do script. Foi assim que achei um erro de tipo no script de combustível.

## JvmHeapHigh
Heap acima de 85% por 10 min.
- Dashboard → JVM: crescimento contínuo após GC indica vazamento; serrilhado alto indica carga.
- Ação: limit de memória maior (`-XX:MaxRAMPercentage=70` acompanha o limit) ou menos carga.

## PodRestarting
Mais de 2 reinícios em 15 min.
- `kubectl describe pod` → `Last State` (OOMKilled, Error, probe falhando).

## PostgresDown
O exporter não conecta no Cloud SQL.
- `gcloud sql instances describe fleet-pg --format='value(state)'` (deve ser RUNNABLE).
- Instância desligada para economizar: `gcloud sql instances patch fleet-pg --activation-policy ALWAYS`.
- Rede: NetworkPolicy `tb-db-egress` e peering do Private Service Access.

## PostgresConnectionsHigh
Mais de 80% das conexões em uso.
- `pg_stat_activity_count` por estado no dashboard; muitas `idle in transaction` indicam problema na aplicação.
