"""Simulador de frota de caminhões fora de estrada para o ThingsBoard (MQTT).

Cada caminhão faz o ciclo cava -> britador -> cava e publica telemetria a cada
PUBLISH_INTERVAL segundos em v1/devices/me/telemetry (usuário MQTT = token do device).

Cenários de falha (variável SCENARIOS), repetidos a cada SCENARIO_PERIOD segundos:
    "CAM-07:overheat:300:300,CAM-12:fuel_drop:480:240,CAM-03:silent:600:180"
    device:tipo:inicio_s:duracao_s
Tipos: overheat (temperatura do motor sobe), fuel_drop (combustível cai parado:
vazamento/roubo), silent (para de transmitir: equipamento sem sinal).

Métricas Prometheus em :METRICS_PORT/metrics, para medir a ingestão de ponta a ponta.
"""

from __future__ import annotations

import json
import logging
import math
import os
import random
import signal
import sys
import threading
import time
from dataclasses import dataclass, field

import paho.mqtt.client as mqtt
from prometheus_client import Counter, Gauge, start_http_server

LOG = logging.getLogger("fleet-simulator")

MQTT_HOST = os.getenv("TB_MQTT_HOST", "tb-mqtt.thingsboard.svc.cluster.local")
MQTT_PORT = int(os.getenv("TB_MQTT_PORT", "1883"))
TOKENS_FILE = os.getenv("TOKENS_FILE", "/etc/fleet/tokens.json")
PUBLISH_INTERVAL = float(os.getenv("PUBLISH_INTERVAL", "5"))
SCENARIOS = os.getenv("SCENARIOS", "CAM-07:overheat:300:300,CAM-12:fuel_drop:480:240,CAM-03:silent:600:180")
SCENARIO_PERIOD = int(os.getenv("SCENARIO_PERIOD", "1800"))
METRICS_PORT = int(os.getenv("METRICS_PORT", "8000"))
TOPIC = "v1/devices/me/telemetry"

# Rota fictícia (região do Quadrilátero Ferrífero, coordenadas ilustrativas).
PIT = (-20.0712, -43.9531)
CRUSHER = (-20.0598, -43.9342)

SENT = Counter("sim_messages_sent_total", "Mensagens de telemetria publicadas", ["result"])
CONNECTED = Gauge("sim_connected_devices", "Devices com sessão MQTT conectada")
SCENARIO_ACTIVE = Gauge("sim_scenario_active", "Cenário de falha ativo (1) ou não (0)", ["device", "scenario"])


@dataclass
class Scenario:
    device: str
    kind: str
    start: int
    duration: int

    def active(self, elapsed: float) -> bool:
        t = elapsed % SCENARIO_PERIOD
        return self.start <= t < self.start + self.duration


def parse_scenarios(spec: str) -> list[Scenario]:
    out = []
    for item in filter(None, (s.strip() for s in spec.split(","))):
        device, kind, start, duration = item.split(":")
        if kind not in {"overheat", "fuel_drop", "silent"}:
            raise ValueError(f"cenário desconhecido: {kind}")
        out.append(Scenario(device, kind, int(start), int(duration)))
    return out


@dataclass
class Truck:
    name: str
    token: str
    phase: float = field(default_factory=random.random)  # posição no ciclo (0..1)
    fuel_pct: float = field(default_factory=lambda: random.uniform(55, 95))
    engine_temp_c: float = field(default_factory=lambda: random.uniform(82, 90))
    client: mqtt.Client | None = None
    connected: bool = False

    # Ciclo: 0-0.1 carga, 0.1-0.5 ida carregado, 0.5-0.6 basculamento, 0.6-1.0 volta vazio.
    def step(self, dt: float, scenarios: set[str]) -> dict:
        self.phase = (self.phase + dt / 900.0) % 1.0  # ciclo de ~15 min
        p = self.phase
        if p < 0.1:
            speed, payload, pos = 0.0, 220.0 * (p / 0.1), PIT
        elif p < 0.5:
            f = (p - 0.1) / 0.4
            speed, payload, pos = random.uniform(22, 32), 220.0, _lerp(PIT, CRUSHER, f)
        elif p < 0.6:
            speed, payload, pos = 0.0, 220.0 * (1 - (p - 0.5) / 0.1), CRUSHER
        else:
            f = (p - 0.6) / 0.4
            speed, payload, pos = random.uniform(32, 45), 0.0, _lerp(CRUSHER, PIT, f)

        # Temperatura: alvo depende de carga; converge suavemente.
        target = 84 + payload / 220.0 * 10
        if "overheat" in scenarios:
            target = 118
        self.engine_temp_c += (target - self.engine_temp_c) * min(1.0, dt / 60.0) + random.uniform(-0.4, 0.4)

        # Combustível: consumo proporcional a velocidade e carga; reabastece abaixo de 15%.
        burn = (0.002 + speed * 0.00012 + payload * 0.000006) * dt
        if "fuel_drop" in scenarios:
            speed = 0.0
            burn = 0.04 * dt  # ~2,4 p.p. por minuto parado: vazamento ou retirada indevida
        self.fuel_pct = max(0.0, self.fuel_pct - burn)
        if self.fuel_pct < 15 and "fuel_drop" not in scenarios:
            self.fuel_pct = 95.0

        vibration = 2.0 + speed * 0.08 + random.uniform(-0.3, 0.3)
        return {
            "lat": round(pos[0] + random.uniform(-0.00005, 0.00005), 6),
            "lon": round(pos[1] + random.uniform(-0.00005, 0.00005), 6),
            "speed_kmh": round(speed, 1),
            "engine_temp_c": round(self.engine_temp_c, 1),
            "fuel_pct": round(self.fuel_pct, 2),
            "vibration_mm_s": round(vibration, 2),
            "payload_t": round(payload, 1),
        }


def _lerp(a: tuple[float, float], b: tuple[float, float], f: float) -> tuple[float, float]:
    # Leve curva para o trajeto não ser uma reta no mapa.
    bend = math.sin(f * math.pi) * 0.002
    return (a[0] + (b[0] - a[0]) * f + bend, a[1] + (b[1] - a[1]) * f - bend)


def connect(truck: Truck) -> None:
    client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id=f"sim-{truck.name}")
    client.username_pw_set(truck.token)  # autenticação por access token do ThingsBoard

    def on_connect(_c, _u, _f, reason_code, _p):
        truck.connected = not reason_code.is_failure
        if reason_code.is_failure:
            LOG.warning("%s: conexão recusada (%s)", truck.name, reason_code)

    def on_disconnect(_c, _u, _f, reason_code, _p):
        truck.connected = False
        LOG.info("%s: desconectado (%s)", truck.name, reason_code)

    client.on_connect = on_connect
    client.on_disconnect = on_disconnect
    client.reconnect_delay_set(min_delay=1, max_delay=30)
    client.connect_async(MQTT_HOST, MQTT_PORT, keepalive=30)
    client.loop_start()
    truck.client = client


def disconnect(truck: Truck) -> None:
    if truck.client:
        truck.client.disconnect()
        truck.client.loop_stop()
        truck.client = None
        truck.connected = False


def main() -> int:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s - %(message)s")
    with open(TOKENS_FILE, encoding="utf-8") as fh:
        tokens: dict[str, str] = json.load(fh)
    scenarios = parse_scenarios(SCENARIOS)
    trucks = [Truck(name, token) for name, token in sorted(tokens.items())]
    LOG.info("%d caminhões, broker %s:%d, cenários=%s", len(trucks), MQTT_HOST, MQTT_PORT, SCENARIOS)

    start_http_server(METRICS_PORT)
    for t in trucks:
        connect(t)
    # Dá tempo às sessões MQTT antes do 1º ciclo (evita contar erro na largada).
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline and not all(t.connected for t in trucks):
        time.sleep(0.2)

    stop = threading.Event()
    signal.signal(signal.SIGTERM, lambda *_: stop.set())
    signal.signal(signal.SIGINT, lambda *_: stop.set())

    t0 = time.monotonic()
    while not stop.is_set():
        elapsed = time.monotonic() - t0
        for truck in trucks:
            active = {s.kind for s in scenarios if s.device == truck.name and s.active(elapsed)}
            for s in scenarios:
                if s.device == truck.name:
                    SCENARIO_ACTIVE.labels(truck.name, s.kind).set(1 if s.active(elapsed) else 0)

            if "silent" in active:
                if truck.client:
                    LOG.info("%s: cenário silent, parando de transmitir", truck.name)
                    disconnect(truck)
                continue
            if truck.client is None:
                connect(truck)

            payload = truck.step(PUBLISH_INTERVAL, active)
            if not truck.connected:
                SENT.labels("error").inc()
                continue
            info = truck.client.publish(TOPIC, json.dumps(payload), qos=1)
            SENT.labels("ok" if info.rc == mqtt.MQTT_ERR_SUCCESS else "error").inc()

        CONNECTED.set(sum(1 for t in trucks if t.connected))
        stop.wait(PUBLISH_INTERVAL)

    for t in trucks:
        disconnect(t)
    return 0


if __name__ == "__main__":
    sys.exit(main())
