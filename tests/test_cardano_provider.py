"""Checks the Cardano provider settings and that every client talks to the configured API.

Run with: pytest tests/test_cardano_provider.py
No network, database or Demeter key is needed: a local HTTP server stands in for the API.
"""
import importlib
import json
import sys
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer

import pytest

ADDRESS = "addr_test1qphe4ktmglgyhwqh42ltf8y2nxxgqvdv6c8tcgp7d637xqwsy7cw3eq0wqtup2fyh54q3e0r0ulvjhd6aewm2l6y7k9q7952rc"
ENV_NAMES = ("CARDANO_NETWORK", "DEMETER_API_KEY", "DEMETER_API_URL", "BLOCKFROST_PROJECT_ID")


def load_provider(monkeypatch, **env):
    for name in ENV_NAMES:
        monkeypatch.delenv(name, raising=False)
    for name, value in env.items():
        monkeypatch.setenv(name, value)
    sys.modules.pop("heron_app.core.cardano_provider", None)
    return importlib.import_module("heron_app.core.cardano_provider")


def test_preprod_uses_the_demeter_preprod_url(monkeypatch):
    p = load_provider(monkeypatch, CARDANO_NETWORK="preprod", DEMETER_API_KEY="k")
    assert p.NETWORK == "preprod"
    assert p.API_URL == "https://cardano-preprod.blockfrost-m1.dmtr.host/api"


def test_mainnet_uses_the_demeter_mainnet_url(monkeypatch):
    p = load_provider(monkeypatch, CARDANO_NETWORK="MAINNET", DEMETER_API_KEY="k")
    assert p.NETWORK == "mainnet"
    assert p.API_URL == "https://cardano-mainnet.blockfrost-m1.dmtr.host/api"


def test_url_override_loses_its_trailing_slash(monkeypatch):
    p = load_provider(
        monkeypatch,
        CARDANO_NETWORK="preprod",
        DEMETER_API_KEY="k",
        DEMETER_API_URL="http://127.0.0.1:1/api/",
    )
    assert p.API_URL == "http://127.0.0.1:1/api"


@pytest.mark.parametrize(
    "env",
    [
        {"CARDANO_NETWORK": "preprod"},
        {"DEMETER_API_KEY": "k"},
        {"CARDANO_NETWORK": "preview", "DEMETER_API_KEY": "k"},
        {"CARDANO_NETWORK": "", "DEMETER_API_KEY": "k"},
    ],
)
def test_missing_or_unsupported_settings_stop_startup(monkeypatch, env):
    with pytest.raises(RuntimeError):
        load_provider(monkeypatch, **env)


@pytest.mark.parametrize(
    "network,url",
    [
        ("mainnet", "https://cardano-preprod.blockfrost-m1.dmtr.host/api"),
        ("preprod", "https://cardano-mainnet.blockfrost-m1.dmtr.host/api"),
    ],
)
def test_url_for_the_other_network_is_refused(monkeypatch, network, url):
    with pytest.raises(RuntimeError):
        load_provider(
            monkeypatch,
            CARDANO_NETWORK=network,
            DEMETER_API_KEY="k",
            DEMETER_API_URL=url,
        )


class FakeApi:
    """Records every request and answers the few routes Heron's clients call."""

    def __init__(self):
        self.requests = []
        owner = self

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):
                owner.requests.append((self.path, dict(self.headers)))
                path = self.path.split("?")[0]
                if path.endswith("/utxos"):
                    body = []
                elif path.endswith("/epochs/latest"):
                    body = {"epoch": 1, "start_time": 0, "end_time": 1, "first_block_time": 0,
                            "last_block_time": 1, "block_count": 1, "tx_count": 1, "output": "0",
                            "fees": "0", "active_stake": None}
                elif "/txs/" in path:
                    body = {"block": "b0"}
                elif "/blocks/" in path:
                    body = {"previous_block": None, "slot": 42}
                else:
                    self.send_response(404)
                    self.end_headers()
                    return
                data = json.dumps(body).encode()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

            def log_message(self, *args):
                pass

        self.server = HTTPServer(("127.0.0.1", 0), Handler)
        self.url = f"http://127.0.0.1:{self.server.server_port}/api"
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def close(self):
        self.server.shutdown()


@pytest.fixture
def fake_api(monkeypatch):
    api = FakeApi()
    monkeypatch.setenv("POSTGRES_PASSWORD", "dummy")
    load_provider(monkeypatch, CARDANO_NETWORK="preprod", DEMETER_API_KEY="demo-key", DEMETER_API_URL=api.url)
    for name in ("heron_app.utils.cardano", "heron_app.workers.tasks"):
        sys.modules.pop(name, None)
    yield api
    api.close()


def assert_sent_with_key(api, route):
    matching = [(path, headers) for path, headers in api.requests if route in path]
    assert matching, f"no request to {route}: {[p for p, _ in api.requests]}"
    path, headers = matching[0]
    assert path.startswith("/api/v0/")
    assert headers.get("project_id") == "demo-key"


def test_balance_lookup_goes_to_the_configured_api(fake_api):
    cardano = importlib.import_module("heron_app.utils.cardano")
    assert cardano.get_balance(ADDRESS) == {"lovelace": "0", "assets": {}}
    assert_sent_with_key(fake_api, "/utxos")


def test_worker_chain_context_goes_to_the_configured_api(fake_api):
    tasks = importlib.import_module("heron_app.workers.tasks")
    tasks._get_chain_context()
    assert_sent_with_key(fake_api, "/epochs/latest")


def test_oura_start_point_lookup_goes_to_the_configured_api(fake_api, monkeypatch):
    monkeypatch.syspath_prepend("oura")
    sys.modules.pop("prepare_oura", None)
    prepare_oura = importlib.import_module("prepare_oura")
    assert prepare_oura.fetch_earlier_block_point("tx1", steps_back=1) == (42, "b0")
    assert_sent_with_key(fake_api, "/txs/tx1")
