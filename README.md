# HERON - handling your queue
## Introduction

Heron is an enterprise grade API which can quickly be deployed and allows entities to easily interact with the Cardano blockchains, without the need of learning how to work with a blockchain.

## Documentation
The API documentation can be found at [https://godspeed-exe.github.io/heron-cardano](https://godspeed-exe.github.io/heron-cardano). This will also be available after deploying Heron on your infrastructure on [http://heron_api_here:8001/docs](http://heron_api_here:8001/docs)

## Requirements
- simple virtual machine with Docker with Linux or WSL
- a Demeter (TxPipe) account with a Blockfrost-compatible port for the network you use (https://demeter.run), and its API key
- at least 1 CIP39 mnemonic

## Functions
+ ✅ load a Cardano wallet
+ ✅ query wallet balance
    + ✅ currently only in Single Address Mode (m/1852'/1815'/0'/0/0)
+ post transactions
    + ✅ single recipient
    + ✅ multiple recipients (only ADA)
    + ✅ multiple recipients (native assets)
    + ✅ attaching metadata
    + ✅ minting assets

## Installation

Since **Heron** does not include a full node, system requirements are fairly low. **Heron** relies on [Demeter](https://demeter.run) by TxPipe to query Cardano blockchain data and submit transactions, through its Blockfrost-compatible API.

Create a Demeter account, create a project and add a **Blockfrost** port for the network you want to work with (each port serves one network, so preprod and mainnet need their own port and key). Its API key and the network name are needed for successfully starting the Docker containers.

### Clone the Heron code from this Github repository.
```` 
git clone https://github.com/Godspeed-exe/heron-cardano.git
```` 
### Move into the folder.
```` 
cd heron-cardano
```` 
### Run this script to initiate all required environment variables.
```` 
./make_env.sh 
```` 

### Launch the docker containers
```` 
docker-compose up --build -d
````

### Database settings (optional)
Set these in the env file. An empty value counts as unset.

| Variable | Default | Meaning |
|---|---|---|
| `POSTGRES_HOST` | `db` | Database host (for an external database; the bundled `db` service is `db`) |
| `POSTGRES_PORT` | `5432` | Database port (the bundled `db` service always listens on 5432) |
| `POSTGRES_DB` | `heron_db` | Database name |
| `POSTGRES_SCHEMA` | `public` | Schema for the tables and `alembic_version`; created by the migrations |

The schema may contain letters, digits and underscore and must not start with a digit; anything else stops startup with an error. Changing the schema on a database that already has data does not move that data.

### Cardano API settings
Set these in the env file.

| Variable | Required | Meaning |
|---|---|---|
| `CARDANO_NETWORK` | yes | `preprod` or `mainnet` |
| `DEMETER_API_KEY` | yes | API key of the Demeter Blockfrost port for that network |
| `DEMETER_API_URL` | no | Overrides the default `https://cardano-<network>.blockfrost-m1.dmtr.host/api`. It must belong to the same network: a mainnet address must contain `mainnet`, a preprod one must not |

The key is sent in the `project_id` header. Demeter keys do not carry the network, so `CARDANO_NETWORK` must match the port the key was created for; a mismatch shows up as authentication errors from the API.

### Oura network (optional)
Oura follows `CARDANO_NETWORK` (`preprod` or `mainnet`), set when `init_oura_config` renders `oura/config.toml` from `oura/config-template.toml`.

| Network | Magic (set by Oura from the chain type) | Default relay |
|---|---|---|
| `preprod` | 1 | `preprod-node.play.dev.cardano.org:3001` |
| `mainnet` | 764824073 | `backbone.cardano.iog.io:3001` |

Set `OURA_NODE_ADDRESS` (`host:port`) in the env file to use another relay. Heron (api, workers and Oura) accepts only `preprod` and `mainnet`: any other `CARDANO_NETWORK`, or an unset `DEMETER_API_KEY`, stops the process at startup with an error.

## Running a mainnet stack

A mainnet stack runs beside the testnet one on the same host. It is a separate compose project (`heron-mainnet`), so it has its own Postgres, Redis, Oura, workers and volumes, its own env file and its own port. Use `compose.prod.yml` plus `compose.mainnet.yml`; the dev `docker-compose.yml` uses fixed container names and cannot run twice.

1. Create the env file outside the repo, for example `/srv/heron/heron-mainnet.env`, from `.env.example`. Set `CARDANO_NETWORK=mainnet` and use the key of a Demeter mainnet port, its own Postgres password and its own `WALLET_ENCRYPTION_KEY`. Do not reuse the testnet values. Losing the encryption key makes the stored wallets unreadable.
2. Start the stack with both files (`docker network create ofc-proxy` must already exist):
   ```
   HERON_ENV_FILE=/srv/heron/heron-mainnet.env docker compose -f compose.prod.yml -f compose.mainnet.yml up -d --build
   ```
   - `compose.mainnet.yml` sets the project name `heron-mainnet`, so containers and the `postgres_data`, `redis_data` and `oura_data` volumes are prefixed with it and nothing is shared with the testnet stack. It needs Docker Compose 2.24 or later. Never run `compose.prod.yml` alone with the mainnet env file: that project is the testnet one.
   - The API is registered on `ofc-proxy` as `heron-mainnet-api` (testnet: `heron-api`). Compose also registers the bare service names (`api`, `worker`, ...) on that network for both stacks, so never address a Heron by `api`; use the two aliases. The gateway uses the aliases.
   - The image is tagged `heron-app:mainnet` (testnet: `heron-app:prod`), so building one stack does not replace the other's image.
   - `HERON_HOST_PORT` is the API port on the host, bound to 127.0.0.1 (default 8002). It must differ from any other port in use.
   - Resource limits (cpus, memory, swap, pids) are set on every service in the override.
3. Create the wallet over the local port only (`http://127.0.0.1:8002`, from the host or an SSH tunnel), never through the public proxy: `/wallets/generate` returns the recovery phrase in its reply, and importing sends it in the request. Write the mnemonic down and keep it offline, never in a repo, chat or log. Anyone with it controls the funds.
4. Fund the wallet with ADA from an exchange or other wallet, and confirm the balance through the API before the first transaction.
5. Point the gateway at the new alias and wallet id (see the gateway README in this project's parent repo).

To stop it: `docker compose -f compose.prod.yml -f compose.mainnet.yml down` (add `-v` only if you want to delete its volumes).

## Troubleshoot

### These containers should be up and running
Check their logs with 'docker logs -f xxxxx'
````
- oura_worker
- heron_worker
- oura
- heron_api
- heron_db
- redis
````



## Getting started

Before being able to process transactions Heron will need to have at least 1 wallet. To load a wallet you'll need a BIP39 mnemonic (24 word recovery phrase). Heron will safely store this and use it to sign transactions before broadcasting them to the network.

This mnemonic can also be opened in Cardano wallets like Lace, Eternl, VESPR.

You can:
- re-use an existing mnemonic
- generate a new mnemnoic through Heron's API (/wallets/generate)

