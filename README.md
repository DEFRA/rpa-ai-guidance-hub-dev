# RPA AI Guidance Hub - Local Development

Local development support for running / developing the RPA AI Guidance Hub locally using Docker Compose.

## Prerequisites

- Docker
- Docker Compose
- Amazon Bedrock with the ability to create inference profiles and guardrails (for LLM access)
- uv - [Installation Guide](https://docs.astral.sh/uv/getting-started/installation/#installing-uv)
- Python 3.13 or higher - We recommend using uv to manage your Python environment.
- Git

## Repositories

| Service | Type | Language |
|---------|------|----------|
| [rpa-ai-guidance-hub-ui](https://github.com/DEFRA/rpa-ai-guidance-hub-ui) | Frontend | JavaScript |
| [rpa-ai-guidance-hub-api](https://github.com/DEFRA/rpa-ai-guidance-hub-api) | Backend | Python |
| [rpa-ai-guidance-hub-search](https://github.com/DEFRA/rpa-ai-guidance-hub-search) | Search | Python |

## Local Development

Clone this repository and sync the environment before running the scripts.

```bash
git clone https://github.com/DEFRA/rpa-ai-guidance-hub-dev

cd rpa-ai-guidance-hub-dev/

uv sync --frozen
```

### Cloning Repositories

This project contains a script to clone all the required repositories. It checks the `service-compose` directory for services and clones any that do not already exist.

```bash
uv run task clone
```

Cloned repositories land in `./repos/`.

### Environment Configuration

Runtime configuration comes from a `.env` file at the repository root.

> [!IMPORTANT]
> The `.env` file must not be committed to version control. It is already listed in `.gitignore`.

An example is provided at `.env.example`:

```bash
cp .env.example .env
```

The UI needs `.env` for its sign-in settings and session cookie password. The compose files supply working defaults for most other variables. Edit it when you need real values (notably a real Bedrock inference profile in `CLAUDE_SONNET_MODEL_CONFIG`).

Note that `.env` holds *host*-oriented endpoints, for running a service directly on your machine against dockerised dependencies. The compose files hard-set the container-oriented equivalents over the top.

| Variable | Default | Required | Description |
|---|---|:---:|---|
| AWS_REGION | eu-west-2 | No | Primary AWS region used by services |
| AWS_DEFAULT_REGION | eu-west-2 | No | Fallback AWS region environment variable |
| AWS_ACCESS_KEY_ID | test | No | AWS access key (use local/test credentials for local dev) |
| AWS_SECRET_ACCESS_KEY | test | No | AWS secret key (use local/test credentials for local dev) |
| AWS_EMF_ENVIRONMENT | local | No | Environment label for EMF (embedded metrics) |
| AWS_EMF_AGENT_ENDPOINT | tcp://127.0.0.1:25888 | No | EMF agent endpoint for metrics ingestion |
| AWS_EMF_LOG_GROUP_NAME | log-group-name | No | CloudWatch EMF log group name (local placeholder) |
| AWS_EMF_LOG_STREAM_NAME | log-stream-name | No | CloudWatch EMF log stream name (local placeholder) |
| AWS_EMF_NAMESPACE | namespace | No | EMF metrics namespace |
| AWS_EMF_SERVICE_NAME | service-name | No | Logical service name for EMF metrics |
| AWS_EMF_SERVICE_TYPE | python-backend-service | No | Service type used by EMF instrumentation |
| FLOCI_ENDPOINT_URL | http://localhost:4566 | No | Floci endpoint for host-side runs; overridden to `http://floci:4566` in compose |
| CDP_UPLOADER_BASE_URL | http://localhost:7337 | No | cdp-uploader endpoint for host-side runs; overridden to `http://cdp-uploader:7337` in compose |
| CDP_UPLOADER_BROWSER_URL | http://localhost:7337 | No | cdp-uploader endpoint as the browser sees it |
| SOURCE_DOCS_S3_BUCKET | rpa-ai-guidance-hub-source-docs | No | Destination bucket for documents uploaded through cdp-uploader |
| AWS_BEARER_TOKEN_BEDROCK | dummy_token_for_bedrock | No | Bedrock bearer token; replace to call a real model |
| CLAUDE_SONNET_MODEL_CONFIG | placeholder profile ARN | No | `model_id,inference_profile[,guardrail_id:guardrail_version]`; the API will not start without it |
| AUTH_PROVIDER | None (the UI uses `entra`) | No | How the UI signs in: `entra`, with the `ENTRA_*` settings, or `local`, as a dev user |
| ENTRA_* | None | With `entra` | Which Entra the UI signs in through. `.env.example` has the values for [aice-entra-stub](#entra-sign-in) |
| DEV_USER_ROLES | None (empty) | No | Comma-separated roles assigned to the UI's dev user when `AUTH_PROVIDER=local` (e.g. `Hub.Editor,Hub.Viewer`). The stub's users have their roles in its clients file |

### Starting the Services

A single docker-compose project orchestrates all three services and their dependencies.

```bash
docker compose up --build
```

To also rebuild automatically when a service's dependency manifest changes (`pyproject.toml`, `package.json`):

```bash
docker compose watch
```

To stop the services:

```bash
docker compose down
```

The services can still be started individually from their own repositories. This project exists to give local development a single common entry point.

| Port | Service |
|---|---|
| 3000 | UI |
| 9229 | UI node inspector (only with `compose.debug.yaml`) |
| 8085 | API |
| 8086 | search |
| 4566 | floci (AWS emulator) |
| 27017 | mongodb |
| 6379 | redis |
| 7337 | cdp-uploader |
| 3010 | aice-entra-stub |
| 9200 | opensearch (`logs` profile) |
| 5601 | OpenSearch Dashboards (`logs` profile) |

Once up: <http://localhost:3000> for the UI, <http://localhost:8085/docs> for the API's Swagger UI, <http://localhost:8086/docs> for search's.

## Logging

Services must emit [ECS](https://www.elastic.co/guide/en/ecs/current/index.html)-compliant logs: structured data nested under `event.*` or `error.*` using the approved fields, as flat top-level keys are silently dropped.

To check locally how your logs will be stored, start the compose project with the opt-in `logs` profile and ECS-formatted logging:

```bash
LOG_FORMAT=ecs docker compose --profile logs up --build
```

Then open OpenSearch Dashboards at <http://localhost:5601> → **Dashboards** and pick your service's dashboard. Lines that would be rejected appear in the `cdp-broken-logs` index. OpenSearch needs about 1 GB of memory.

## File Uploads

`cdp-uploader` is included so the document-upload flow can be developed locally. A service starts an upload by POSTing to `http://cdp-uploader:7337/initiate` with a destination bucket and redirect URL; the browser then posts the file to the returned `uploadUrl`. Files land in `cdp-uploader-quarantine`, are virus-scanned, and clean ones are copied to the destination bucket — `rpa-ai-guidance-hub-source-docs`, created at startup by `compose/floci/start.d/10-setup-resources.sh`.

Scanning is mocked (`MOCK_VIRUS_SCAN_ENABLED`), so every upload is reported clean after ~3 seconds and no ClamAV container is needed.

Neither service consumes the uploader yet. The environment variables are in place; the config entries that read them are not.

```bash
# what has been uploaded so far
docker compose exec floci aws s3 ls s3://rpa-ai-guidance-hub-source-docs --endpoint-url=http://localhost:4566
```

## Entra Sign-in

`aice-entra-stub` is a stand-in for Microsoft Entra ID, so the UI can run its real Entra sign-in locally and the journey and perf tests can sign in through it, without a real account. It always runs, like cdp-uploader. Its published image has no arm64 build, so Docker builds it from a pinned commit of [its repository](https://github.com/DEFRA/aice-entra-stub), without a clone in `repos/`. To upgrade it, change the commit and the version beside it in `dependencies/aice-entra-stub.yaml`, then run `docker compose up -d --build`.

The UI uses it only when `.env` says so: the compose files have no sign-in defaults. `.env.example` has the `AUTH_PROVIDER` and `ENTRA_*` values for the stub, so copy them into a `.env` made before it was added, in place of any real Entra's. To skip Entra, set `AUTH_PROVIDER=local`, which signs in a dev user with `DEV_USER_ROLES`. Signing in at <http://localhost:3000> then sends the browser to the stub's list of users. Don't keep a real Entra's `ENTRA_CLIENT_SECRET` in `.env` while pointing the UI at the stub: the UI would send it to the stub. The stub is at `http://entra-stub.localhost:3010`: a `.localhost` name, which browsers resolve to 127.0.0.1 and the compose network resolves to the stub's container, so the browser and the UI's server reach it at one URL.

The stub's clients file is `compose/aice-entra-stub/clients.json`: the UI, with the secret `not-a-secret`, and the users to sign in as. `compose/floci/start.d/02-aice-entra-stub.sh` uploads it to the `aice-entra-stub-clients` bucket at startup. To change the clients, edit the file and restart floci, or copy a file over it; the stub reads it again within a minute:

```bash
docker compose exec floci aws s3 cp /etc/floci/seed/aice-entra-stub/clients.json s3://aice-entra-stub-clients/clients.json --endpoint-url=http://localhost:4566
```

## Live Reload

All three services build their `development` target and bind-mount source from `repos/`:

- **API** and **search** — uvicorn reloads on changes under `app/`.
- **UI** — `node --watch` restarts the server on changes under `src/`. Vite rebuilds the client-side assets on changes under `src/client`, and the server then restarts to serve them. Only dependency changes need `docker compose up --build` (or `docker compose watch`).

## Network

All services run on a shared Docker network named `rpa-ai-guidance-hub` to enable inter-service communication.

## Script Documentation

### Clone

Clones the repository for each microservice into `./repos/`.

```bash
uv run task clone
```

### Pull

Pulls the latest remote changes for each microservice on its current branch.

```bash
uv run task pull
```

### Update

Switches to and pulls the latest main branch for each microservice.

```bash
uv run task update
```

### Convert

Converts Word guidance documents with the API repository's own parser
(`scripts/parse_docx.py`), writing them under `data/output/` in the managed docs bucket's layout:
`<document id>/<version id>/content.md`, with pictures in `<document id>/assets/`. Each
conversion is a new document under fresh uuids, even of a document converted before.
A `.docx` is looked up in `data/input/` when it is not a path that exists. Nothing
document-related is installed here: the parse runs in the repository that owns it, so what comes
out is what the application would produce.

To add a version to a document instead, convert the newer `.docx` with the `documentId` an
earlier conversion printed. The version written last is the latest.

```bash
uv run task convert "<document>.docx"     # or several; --into DIR to write elsewhere
uv run task convert "<newer>.docx" --document-id <documentId>
```

### Audit

Reports what the conversion loses, with the API repository's own audit (`scripts/audit_docx.py`):
the share of each Word section the Markdown covers, and the words, URLs and marks that never
reached it. Nothing is written; the report goes to the console.

When Node is installed and the UI repository has its `node_modules`, the converted Markdown also
takes a round trip through the guide editor (the UI's `scripts/round-trip-markdown.js`), loaded
and saved as a designer would. The audit then scores what survives the save too, and lists each
line the load and save changes, or says nothing changed. Without them, the audit runs without the
round trip and says so.

```bash
uv run task audit "<document>.docx"      # or several; --top N to list more missing words
```

### Publish

Sends the search service a publish trigger (`PUT /documents/{id}/versions/{versionId}`) for the
latest version of every guide in the API's Mongo, so search indexes them. The trigger names the
content by its `contentUrl`; nothing reads S3 here. Search answers 202 and indexes in the
background, so whether indexing worked is in search's log.

`scripts/publish_to_search.py` reads Mongo with the API's own code, so it runs in the API
repository's environment. It takes the API's settings from the API repository's `.env` when it
has one, else from this repository's `.env`, and says which. Quote any value there that has
spaces, as this repository's `.env.example` does: `uv` stops reading the file at the first that
is not, with a warning.
Mongo and search must be up (`docker compose up`).

```bash
uv run task publish --dry-run --limit 3    # print what would be sent
uv run task publish                        # every guide
uv run task publish --document-id <uuid>   # repeatable; also --limit N, --delay SECONDS, --url URL
```

`--url` defaults to `http://localhost:8086`. `--mode sns` is stubbed until search has an SNS
consumer.
