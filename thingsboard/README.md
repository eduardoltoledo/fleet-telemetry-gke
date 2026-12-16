# Configuração de negócio no ThingsBoard

Os devices são criados por `simulator/provision.py` (perfil "Caminhao fora de estrada", atributo `inactivityTimeout` de 60 s). Regras de alarme e dashboard são configuradas na UI e **exportadas para esta pasta** em JSON.

## Regras de alarme (perfil "Caminhao fora de estrada")

| Alarme | Severidade | Condição | Limpa quando |
| --- | --- | --- | --- |
| Superaquecimento | CRITICAL | `engine_temp_c > 105` por 30 s | `engine_temp_c < 95` |
| Queda anômala de combustível | MAJOR | `fuel_pct` cai mais de 5 pontos em 2 min com `speed_kmh = 0` | sem queda por 5 min |
| Equipamento sem sinal | MAJOR | device inativo (`active = false`) | device volta a enviar |

Cenários do simulador (relógio reinicia a cada 30 min ou com `scripts/demo.sh restart-scenarios`):

| Caminhão | Cenário | Início | Duração |
| --- | --- | --- | --- |
| CAM-07 | overheat | 5 min | 5 min |
| CAM-12 | fuel_drop | 8 min | 4 min |
| CAM-03 | silent | 10 min | 3 min |

## Arquivos exportados

- `device-profile.json`: perfil com as regras de alarme
- `dashboard-frota.json`: mapa, temperatura, combustível e alarmes
