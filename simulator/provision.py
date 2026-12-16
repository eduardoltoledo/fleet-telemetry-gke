"""Cria (ou reaproveita) os devices da frota no ThingsBoard via API REST.

Uso (com port-forward para o tb-node na 8080):
    TB_URL=http://localhost:8080 TB_USER=<tenant admin> TB_PASSWORD=<senha> \
        python3 provision.py > tokens.json

- Os access tokens são gerados aqui (aleatórios) e saem só no stdout, que o script
  scripts/60-simulator.sh grava direto num Secret do Kubernetes. Nada vai para o git.
- Device "type" = nome do perfil; o ThingsBoard cria o perfil se não existir.
- inactivityTimeout (atributo de servidor) habilita o estado ativo/inativo usado
  pelo alarme "sem sinal".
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

TB_URL = os.environ.get("TB_URL", "http://localhost:8080").rstrip("/")
TB_USER = os.environ["TB_USER"]
TB_PASSWORD = os.environ["TB_PASSWORD"]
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


def main() -> int:
    jwt = call("POST", "/api/auth/login", body={"username": TB_USER, "password": TB_PASSWORD})["token"]
    tokens: dict[str, str] = {}
    for i in range(1, FLEET_SIZE + 1):
        name = f"CAM-{i:02d}"
        found = call("GET", f"/api/tenant/devices?deviceName={urllib.parse.quote(name)}", jwt)
        if found:
            device_id = found["id"]["id"]
            creds = call("GET", f"/api/device/{device_id}/credentials", jwt)
            tokens[name] = creds["credentialsId"]
            print(f"{name}: já existia", file=sys.stderr)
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
            print(f"{name}: criado", file=sys.stderr)
        call(
            "POST",
            f"/api/plugins/telemetry/DEVICE/{device_id}/attributes/SERVER_SCOPE",
            jwt,
            {"inactivityTimeout": INACTIVITY_MS},
        )
    json.dump(tokens, sys.stdout)
    return 0


if __name__ == "__main__":
    sys.exit(main())
