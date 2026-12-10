import os
import psycopg2
import requests
from jinja2 import Template

from heron_app.core.config import settings

# Configuration
BLOCKFROST_API_KEY = os.getenv("BLOCKFROST_PROJECT_ID")
if not BLOCKFROST_API_KEY:
    raise SystemExit("BLOCKFROST_PROJECT_ID is not set.")
network = BLOCKFROST_API_KEY[:7].lower()

# Default public relay per network. OURA_NODE_ADDRESS overrides it.
# Oura v2 derives the network magic from [chain] type: preprod = 1, mainnet = 764824073.
OURA_NETWORKS = {
    "preprod": {"node": "preprod-node.play.dev.cardano.org:3001"},
    "mainnet": {"node": "backbone.cardano.iog.io:3001"},
}
OURA_TEMPLATE_PATH = "/app/oura/config-template.toml"
OURA_CONFIG_PATH = "/app/oura/config.toml"


def get_pending_transaction_hash():
    conn = psycopg2.connect(
        host=settings.POSTGRES_HOST,
        port=settings.POSTGRES_PORT,
        user=settings.POSTGRES_USER,
        password=settings.POSTGRES_PASSWORD,
        dbname=settings.POSTGRES_DB,
        **settings.DB_CONNECT_ARGS,
    )
    cur = conn.cursor()
    cur.execute("""
        SELECT tx_hash FROM transactions
        WHERE status = 'submitted'
        ORDER BY created_at ASC LIMIT 1
    """)
    row = cur.fetchone()
    cur.close()
    conn.close()
    return row[0] if row else None


def fetch_earlier_block_point(tx_hash, steps_back=10):
    headers = {"project_id": BLOCKFROST_API_KEY}

    # Step 1: Get the block hash for the transaction
    tx_url = f"https://cardano-{network}.blockfrost.io/api/v0/txs/{tx_hash}"
    tx_response = requests.get(tx_url, headers=headers)
    if tx_response.status_code != 200:
        raise Exception(f"❌ Failed to fetch tx info from Blockfrost: {tx_response.text}")
    block_hash = tx_response.json()["block"]

    # Step 2: Walk back N blocks
    current_hash = block_hash
    for _ in range(steps_back):
        block_url = f"https://cardano-{network}.blockfrost.io/api/v0/blocks/{current_hash}"
        block_response = requests.get(block_url, headers=headers)
        if block_response.status_code != 200:
            raise Exception(f"❌ Failed to fetch block info: {block_response.text}")
        block_data = block_response.json()
        if not block_data.get("previous_block"):
            break  # We reached genesis
        current_hash = block_data["previous_block"]

    # Step 3: Get slot of final block
    final_block_url = f"https://cardano-{network}.blockfrost.io/api/v0/blocks/{current_hash}"
    final_response = requests.get(final_block_url, headers=headers)
    if final_response.status_code != 200:
        raise Exception(f"❌ Failed to fetch final block info: {final_response.text}")
    final_data = final_response.json()
    return final_data["slot"], current_hash


def oura_network_settings():
    if network not in OURA_NETWORKS:
        raise SystemExit(
            f"Oura supports preprod and mainnet only; BLOCKFROST_PROJECT_ID prefix is '{network}'."
        )
    node = os.getenv("OURA_NODE_ADDRESS") or OURA_NETWORKS[network]["node"]
    return network, node


def render_oura_config(starting_point_type, slot=None, block_hash=None):
    chain, node = oura_network_settings()
    with open(OURA_TEMPLATE_PATH, "r") as f:
        template = Template(f.read())

    rendered = template.render(
        starting_point_type=starting_point_type,
        slot=slot,
        block_hash=block_hash,
        chain=chain,
        node=node,
    )

    with open(OURA_CONFIG_PATH, "w") as f:
        f.write(rendered)
    print(f"✅ Oura config written with start: {starting_point_type} {slot or ''} {block_hash or ''}")


def main():
    tx_hash = get_pending_transaction_hash()

    if tx_hash:
        print(f"🔍 Found pending tx: {tx_hash}")
        slot, block_hash = fetch_earlier_block_point(tx_hash, steps_back=10)

        if os.path.exists("/app/oura/cursor"):
            os.remove("/app/oura/cursor")
            print("🗑️ Removed /cursor file")
        print(f"📦 Using Point: [ {slot}, \"{block_hash}\" ]")
        render_oura_config("Point", slot, block_hash)
    else:
        print("🟢 No pending txs found. Starting from Tip.")
        render_oura_config("Tip")


if __name__ == "__main__":
    print(f"🔧 DB: host={settings.POSTGRES_HOST} port={settings.POSTGRES_PORT} database={settings.POSTGRES_DB} schema={settings.POSTGRES_SCHEMA or '(default)'}")
    print(f"🌐 Cardano network: {network}")
    main()