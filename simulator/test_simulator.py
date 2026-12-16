import os

os.environ.setdefault("SCENARIOS", "CAM-07:overheat:300:300")

import simulator


def test_parse_scenarios():
    s = simulator.parse_scenarios("CAM-07:overheat:300:300,CAM-03:silent:600:180")
    assert [x.kind for x in s] == ["overheat", "silent"]
    assert s[0].active(310) and not s[0].active(10)


def test_overheat_raises_temperature():
    t = simulator.Truck("CAM-07", "x")
    t.engine_temp_c = 85
    for _ in range(120):
        payload = t.step(5, {"overheat"})
    assert payload["engine_temp_c"] > 105


def test_fuel_drop_while_stopped():
    t = simulator.Truck("CAM-12", "x")
    t.fuel_pct = 80
    before = t.fuel_pct
    for _ in range(24):  # 2 min
        payload = t.step(5, {"fuel_drop"})
    assert payload["speed_kmh"] == 0
    assert before - payload["fuel_pct"] > 4


def test_normal_payload_ranges():
    t = simulator.Truck("CAM-01", "x")
    for _ in range(200):
        p = t.step(5, set())
        assert 0 <= p["fuel_pct"] <= 100
        assert 70 < p["engine_temp_c"] < 100
        assert 0 <= p["payload_t"] <= 220
