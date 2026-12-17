# Segurança

Os controles por camada estão no [README](../README.md#5-segurança). Aqui ficam a superfície exposta, o que testei, o que aceitei e o resultado das varreduras.

## O que fica exposto

| Porta | De onde | Para onde | Proteção |
| --- | --- | --- | --- |
| 443 e 80 | internet | LB → `tb-node:8080` | TLS 1.2+, 80 redireciona, Cloud Armor, login do ThingsBoard |
| 443 | IPs autorizados | control plane do GKE | authorized networks + IAM |

Nós, Cloud SQL, MQTT, Grafana e Prometheus não têm acesso público. Grafana e Prometheus são acessados por `kubectl port-forward`.

## Testes feitos na borda

| Requisição | Resultado |
| --- | --- |
| `GET /login` | 200 |
| `GET /actuator/prometheus` | 403 (Cloud Armor) |
| `GET /actuator/health` | 403 |
| `GET /ACTUATOR/prometheus` | 403 |
| `GET /%61ctuator/prometheus` | 403 |
| `GET /api/noauth/../../actuator/prometheus` | 403 |
| `GET http://.../login` | 301 para HTTPS |

## Riscos aceitos

| Risco | Por que aceitei | Como resolveria |
| --- | --- | --- |
| `/actuator/prometheus` sem autenticação dentro do cluster | Bloqueado na borda e restrito por NetworkPolicy ao namespace de monitoring | Porta de management separada ou auth no scrape |
| Fila em memória e uma réplica | Prazo | Kafka, microserviços, HA |
| pg-exporter usando o usuário da aplicação | Prazo | Usuário só com `pg_monitor` |
| Grafana e Prometheus sem SSO | Não estão expostos | IAP ou OIDC com MFA |
| `monitoring` em Pod Security `privileged` | node-exporter precisa do host | Namespace só para o node-exporter |
| Endpoint do control plane público (restrito por IP) | Sem bastion no prazo | Endpoint privado + IAP |
| DNS liberado na porta 53 para qualquer destino | Restringir ao kube-dns quebrou a resolução no Dataplane V2 | Investigar o seletor correto ou usar FQDN network policy |

## Trivy

Política: a imagem própria (simulador) quebra o pipeline se tiver CVE CRITICAL com correção disponível. Imagem de terceiro só gera relatório, e eu faço a triagem.

| Alvo | Resultado | Ação |
| --- | --- | --- |
| `thingsboard/tb-node:4.3.1.9` (Debian 13.8) | 0 CRITICAL com correção nos pacotes do SO | Acompanhar os patches da linha 4.3 LTS |
| `fleet-simulator` | 0 CRITICAL | Gate ativo no CI |
| Terraform | Cloud SQL sem TLS obrigatório (GCP-0015, HIGH) | Corrigido: `ssl_mode = ENCRYPTED_ONLY` |
| Manifests | Rootfs gravável no tb-node (KSV-0014, HIGH) | Corrigido: `readOnlyRootFilesystem` + emptyDir em `/tmp` e `/home/thingsboard` |

Na primeira versão do CI, o Trivy olhava os manifests oficiais sem os meus patches e acusava falhas que não chegavam ao cluster. Agora ele varre os manifests já renderizados.

## CI

As Actions são fixadas por SHA de commit, porque em março de 2026 as tags do `trivy-action` foram reescritas por um atacante (CVE-2026-33634). Trivy em versão fixa. O `GITHUB_TOKEN` só tem `contents: read`. O gitleaks varre o histórico inteiro a cada push.
