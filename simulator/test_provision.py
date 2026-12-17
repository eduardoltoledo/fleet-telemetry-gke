"""Confere se a configuração exportada do ThingsBoard bate com o que o simulador envia."""

import provision

import simulator


def sent_keys() -> set[str]:
    return set(simulator.Truck("CAM-01", "x").step(5, set()))


def test_rules_reference_existing_keys():
    rules = provision.load("calculated-fields.json")
    produced = set(sent_keys())
    for rule in rules:  # na ordem em que são aplicadas
        cfg = rule["configuration"]
        for arg in cfg["arguments"].values():
            key = arg["refEntityKey"]["key"]
            assert key in produced, f"{rule['name']} usa '{key}', que ninguém envia"
        if rule["type"] == "SCRIPT":
            produced.add("fuel_drop_2m")
            assert "fuel_drop_2m" in cfg["expression"]


def test_three_alarms_with_expected_severity():
    alarms = {r["name"]: r for r in provision.load("calculated-fields.json") if r["type"] == "ALARM"}
    assert set(alarms) == {"Superaquecimento do motor", "Queda anômala de combustível", "Equipamento sem sinal"}
    assert "CRITICAL" in alarms["Superaquecimento do motor"]["configuration"]["createRules"]


def test_dashboard_targets_the_fleet_profile_and_has_no_ids():
    dash = provision.load("dashboard-frota.json")
    assert "id" not in dash and "tenantId" not in dash
    aliases = dash["configuration"]["entityAliases"].values()
    assert all(a["filter"]["deviceTypes"] == [provision.PROFILE] for a in aliases)
    assert provision.load("device-profile.json")["name"] == provision.PROFILE
