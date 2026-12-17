"""Prepara o ThingsBoard para a frota via API REST: devices, regras e dashboard.

Uso (com port-forward para o tb-node na 8080):
    TB_URL=http://localhost:8080 TB_USER=<tenant admin> TB_PASSWORD=<senha> \
        python3 provision.py > tokens.json
(ou TB_TOKEN=<jwt do tenant admin> no lugar de usuário e senha)

- Devices: cria CAM-01..CAM-20 ou reaproveita os existentes. Os access tokens são
  gerados aqui e saem só no stdout, que o scripts/60-simulator.sh grava direto num
  Secret do Kubernetes. Nada vai para o git.
- Device "type" = nome do perfil; o ThingsBoard cria o perfil se não existir.
- inactivityTimeout (atributo de servidor) controla o estado ativo/inativo do device.
- Regras: aplica thingsboard/calculated-fields.json no perfil (cria ou atualiza por nome).
- Dashboard: importa thingsboard/dashboard-frota.json se ainda não existir um com o
  mesmo título (não sobrescreve ajustes feitos na UI).
Só biblioteca padrão: roda no Cloud Shell sem pip install.
"""

from __future__ import annotations

import json
import os
import secrets
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

TB_URL = os.environ.get("TB_URL", "http://localhost:8080").rstrip("/")
CONFIG_DIR = Path(os.environ.get("TB_CONFIG_DIR", Path(__file__).resolve().parent.parent / "thingsboard"))
FLEET_SIZE = int(os.environ.get("FLEET_SIZE", "20"))
PROFILE = os.environ.get("DEVICE_PROFILE", "Caminhao fora de estrada")
INACTIVITY_MS = int(os.environ.get("INACTIVITY_TIMEOUT_MS", "60000"))


def call(method: str, path: str, token: str | None = None, body: dict | None = None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(f"{TB_URL}{path}", data=data, method=method)
    req.add_header("Content-Type", "application/json")
    if token:
        req.add_header("X-Authorization", f"Bearer {token}")
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            raw = resp.read()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as err:
        if err.code == 404:
            return None
        raise SystemExit(f"{method} {path} -> HTTP {err.code}: {err.read().decode()[:300]}")


def log(msg: str) -> None:
    print(msg, file=sys.stderr)


def login() -> str:
    if os.environ.get("TB_TOKEN"):
        return os.environ["TB_TOKEN"]
    body = {"username": os.environ["TB_USER"], "password": os.environ["TB_PASSWORD"]}
    return call("POST", "/api/auth/login", body=body)["token"]


def provision_devices(jwt: str) -> dict[str, str]:
    tokens: dict[str, str] = {}
    for i in range(1, FLEET_SIZE + 1):
        name = f"CAM-{i:02d}"
        found = call("GET", f"/api/tenant/devices?deviceName={urllib.parse.quote(name)}", jwt)
        if found:
            device_id = found["id"]["id"]
            creds = call("GET", f"/api/device/{device_id}/credentials", jwt)
            tokens[name] = creds["credentialsId"]
            log(f"{name}: já existia")
        else:
            token = secrets.token_urlsafe(20)
            device = call(
                "POST",
                f"/api/device?accessToken={urllib.parse.quote(token)}",
                jwt,
                {"name": name, "type": PROFILE, "label": f"Caminhão {i:02d}"},
            )
            device_id = device["id"]["id"]
            tokens[name] = token
            log(f"{name}: criado")
        call(
            "POST",
            f"/api/plugins/telemetry/DEVICE/{device_id}/attributes/SERVER_SCOPE",
            jwt,
            {"inactivityTimeout": INACTIVITY_MS},
        )
    return tokens


def load(name: str):
    return json.loads((CONFIG_DIR / name).read_text(encoding="utf-8"))


def apply_rules(jwt: str) -> None:
    q = urllib.parse.quote(PROFILE)
    profiles = call("GET", f"/api/deviceProfiles?pageSize=100&page=0&textSearch={q}", jwt)["data"]
    profile_id = next(p["id"]["id"] for p in profiles if p["name"] == PROFILE)
    existing = {}
    for cf_type in ("SCRIPT", "ALARM"):
        page = call("GET", f"/api/DEVICE_PROFILE/{profile_id}/calculatedFields?pageSize=100&page=0&type={cf_type}", jwt)
        existing.update({cf["name"]: cf for cf in page["data"]})
    # A ordem do arquivo importa: o SCRIPT que gera fuel_drop_2m vem antes do alarme que o usa.
    for rule in load("calculated-fields.json"):
        body = dict(rule, entityId={"entityType": "DEVICE_PROFILE", "id": profile_id})
        current = existing.get(rule["name"])
        if current:
            body.update(id=current["id"], version=current.get("version"))
        call("POST", "/api/calculatedField", jwt, body)
        log(f"regra '{rule['name']}': {'atualizada' if current else 'criada'}")


def import_dashboard(jwt: str) -> None:
    dashboard = load("dashboard-frota.json")
    q = urllib.parse.quote(dashboard["title"])
    found = call("GET", f"/api/tenant/dashboards?pageSize=100&page=0&textSearch={q}", jwt)["data"]
    if any(d["title"] == dashboard["title"] for d in found):
        log(f"dashboard '{dashboard['title']}': já existia")
        return
    call("POST", "/api/dashboard", jwt, dashboard)
    log(f"dashboard '{dashboard['title']}': importado")


def main() -> int:
    jwt = login()
    tokens = provision_devices(jwt)
    apply_rules(jwt)
    import_dashboard(jwt)
    json.dump(tokens, sys.stdout)
    return 0


if __name__ == "__main__":
    sys.exit(main())
