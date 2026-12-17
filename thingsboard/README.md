# Configuração de negócio no ThingsBoard

Montei regras e dashboard na instância e exportei para esta pasta. O `simulator/provision.py` (chamado pelo `scripts/60-simulator.sh`) cria os devices (perfil "Caminhao fora de estrada", `inactivityTimeout` de 60 s), aplica as regras no perfil e importa o dashboard, então um ambiente novo sobe igual. O `simulator/test_provision.py` confere no CI se cada regra usa uma chave que o simulador realmente envia.

No ThingsBoard 4.3 as regras de alarme não ficam mais dentro do perfil do device: são *calculated fields* do tipo `ALARM` vinculados ao perfil. Por isso o `device-profile.json` sai com `alarms: null` e as regras ficam em `calculated-fields.json`.

## Regras (perfil "Caminhao fora de estrada")

| Nome | Tipo | Severidade | Dispara | Limpa |
| --- | --- | --- | --- | --- |
| Queda de combustível em 2 min | SCRIPT | - | grava `fuel_drop_2m`: soma das quedas entre leituras consecutivas na janela de 2 min | - |
| Superaquecimento do motor | ALARM | CRITICAL | `engine_temp_c > 105` por 30 s | `engine_temp_c < 95` |
| Queda anômala de combustível | ALARM | MAJOR | `fuel_drop_2m > 3` com `speed_kmh = 0` | `fuel_drop_2m < 1` |
| Equipamento sem sinal | ALARM | MAJOR | nenhuma telemetria por 60 s | volta a chegar telemetria |

Sobre a queda de combustível: a primeira versão comparava a primeira e a última leitura da janela. Ao reiniciar o simulador cada caminhão volta com um nível aleatório, e isso gerou alarmes falsos em caminhões parados. A versão atual ignora variações de 3 p.p. ou mais numa única leitura (reinício do coletor, reabastecimento) e soma só a perda gradual. Um vazamento de 0,2 p.p. a cada 5 s acumula ~4,6 p.p. em 2 min; o consumo normal parado fica abaixo de 0,5.

Cenários do simulador (relógio reinicia a cada 30 min ou com `scripts/demo.sh restart-scenarios`):

| Caminhão | Cenário | Início | Duração | Alarme esperado |
| --- | --- | --- | --- | --- |
| CAM-07 | overheat | 5 min | 5 min | Superaquecimento do motor (~1 min após o início) |
| CAM-12 | fuel_drop | 8 min | 4 min | Queda anômala de combustível (~1,5 min após o início) |
| CAM-03 | silent | 10 min | 3 min | Equipamento sem sinal (~1 min após o início) |

## Dashboard "Frota - visão operacional"

- mapa com a posição dos caminhões (cor do marcador pela temperatura do motor)
- alarmes ativos
- status por caminhão: sinal, velocidade, temperatura, combustível, carga
- temperatura do motor de toda a frota com a linha de 105 °C

O alias "Caminhões" filtra por tipo de device, então caminhões novos entram no dashboard sem edição.

Acesso de avaliação: usuário do customer "Avaliacao", com os 20 devices e o dashboard atribuídos. Usuário de customer não altera perfis, regras nem dashboards. A credencial é enviada por fora do repositório.

## Arquivos

- `device-profile.json`: perfil dos caminhões
- `calculated-fields.json`: as quatro regras acima
- `dashboard-frota.json`: dashboard (importável em Dashboards > Importar)

O usuário de avaliação (customer "Avaliacao") é criado à mão e não está no script, porque carrega e-mail e senha.
