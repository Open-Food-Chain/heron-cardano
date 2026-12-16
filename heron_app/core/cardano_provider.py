"""Cardano chain-data provider settings, read once for the API, the workers and Oura.

Demeter (TxPipe) serves a Blockfrost-compatible API, so the Blockfrost client
libraries are still used to talk to it. Each Demeter key belongs to one network
and does not say which, so the network is set explicitly.
"""
from heron_app.core.config import _env

NETWORKS = ("preprod", "mainnet")
DEMETER_API_URL = "https://cardano-{network}.blockfrost-m1.dmtr.host/api"
LEGACY_API_URL = "https://cardano-{network}.blockfrost.io/api"

NETWORK = (_env("CARDANO_NETWORK") or "").lower()
API_KEY = _env("DEMETER_API_KEY")
API_URL = _env("DEMETER_API_URL")

_legacy_key = _env("BLOCKFROST_PROJECT_ID")
if not API_KEY and _legacy_key:
    # Old setup: the key prefix names the network and the key is a Blockfrost one.
    API_KEY = _legacy_key
    NETWORK = NETWORK or _legacy_key[:7].lower()
    API_URL = API_URL or LEGACY_API_URL.format(network=NETWORK)

if not API_KEY:
    raise RuntimeError("DEMETER_API_KEY environment variable is not set.")

if NETWORK not in NETWORKS:
    raise RuntimeError(
        f"CARDANO_NETWORK is '{NETWORK or '(unset)'}'. Heron runs on 'preprod' or 'mainnet' only."
    )

API_URL = (API_URL or DEMETER_API_URL.format(network=NETWORK)).rstrip("/")

# pycardano reads the network from the URL: any URL containing "mainnet" is mainnet.
if ("mainnet" in API_URL) != (NETWORK == "mainnet"):
    raise RuntimeError(
        f"DEMETER_API_URL does not match CARDANO_NETWORK '{NETWORK}': "
        "a mainnet URL must contain 'mainnet' and a preprod URL must not."
    )
