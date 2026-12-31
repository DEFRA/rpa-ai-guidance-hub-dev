# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repository is

This is **not** the application. It is the local-development orchestrator for the RPA AI Guidance Hub: a Docker Compose project plus `uv`/`taskipy` scripts that clone and run the actual service repositories together with their dependencies. The application code lives in separate repos that this project checks out into `repos/`:

- `rpa-ai-guidance-hub-api` — Python/FastAPI backend (port 8085)
- `rpa-ai-guidance-hub-search` — Python/FastAPI search service (port 8086)
- `rpa-ai-guidance-hub-ui` — JavaScript/hapi frontend (port 3000)

Changes here are about *how services are wired up locally* (compose files, init scripts, env defaults, clone/pull tooling), not about the services' own logic.

Each service repo also ships its own `compose.yml` for running that service standalone. Those are deliberately **not** `include`d here — they each declare their own `floci`, `redis`, `mongodb`, `cdp-tenant` network and `mongodb-data` volume, which would collide. This project owns the shared infrastructure once.

`rpa-ai-guidance-hub-dev.code-workspace` is a VS Code workspace that opens this repo and both cloned service repos together.

## Commands

```bash
uv sync --frozen          # install this repo's tooling (ruff, taskipy)
uv run task clone         # clone every service into ./repos/ (skips existing)
uv run task pull          # git pull each cloned service on its current branch
uv run task update        # checkout main + pull each cloned service
docker compose up --build # build and run all services + dependencies
docker compose watch      # as above, plus rebuild on dependency-manifest changes
docker compose down       # stop everything
ruff check . && ruff format .   # lint / format the Python scripts
```

There is no test suite in this repo.

## How the orchestration fits together

- `compose.yaml` is the single entry point. It `include`s one compose file per service from `service-compose/` and per third-party dependency from `dependencies/`, then defines the shared infrastructure: `floci`, `mongodb`, `redis`.
- **`service-compose/*.yaml` filenames are load-bearing.** The clone/pull/update scripts derive each repo name by stripping `.yaml` from these filenames and cloning `https://github.com/DEFRA/<name>.git`. Adding a service means adding both a `service-compose/<repo-name>.yaml` and its `include` in `compose.yaml`. This is why third-party services we do not develop live in `dependencies/` instead — a `service-compose/cdp-uploader.yaml` would make the scripts clone the uploader's source.
- Services build from `../repos/<name>` using the `development` build target and bind-mount source for live reload. Both also use compose `develop.watch` to rebuild when their dependency manifest changes (`pyproject.toml` / `package.json`) — that half only takes effect under `docker compose watch`.
  - **API** reloads via uvicorn: `PYTHON_ENV=development` sets `reload=True` in `app/entrypoints/fastapi.py`, watching the bind-mounted `app/`.
  - **UI** reloads via `npm run start:dev`, which runs two watchers: `vite build --watch` rebuilds the client assets from `src/client` into `/home/node/.public`, and `node --watch` restarts the server when a watched `src/` directory or `.public` changes (the `--watch-path` list in the UI's `server:watch` script). File events reach the container through the bind mount; no polling is needed. Port 9229 is not published by default; add `-f compose.debug.yaml` to run the UI under `node --inspect-brk` with 9229 on localhost.
- **`floci`** (image `floci/floci`) is a LocalStack-style AWS emulator on port 4566 providing S3, SQS and SNS. Scripts in `compose/floci/start.d/` run at startup in filename order; the final `99-ready.sh` writes `/tmp/READY`, which the healthcheck greps so dependents wait until AWS setup is complete.
  - `01-cdp-uploader.sh` — creates cdp-uploader's own quarantine bucket and scan queues; do not add app resources here.
  - `02-aice-entra-stub.sh` — creates aice-entra-stub's `aice-entra-stub-clients` bucket and uploads its clients file from `compose/aice-entra-stub/clients.json` (mounted into floci), which the stub needs to start.
  - `10-setup-resources.sh` — creates app-specific resources (the hub's buckets, its conversions queue, search's `indexing` and FIFO `index_sync` queues, each with a `-deadletter` queue, the API's `guide_events` SNS topic, and the topic's subscription from the indexing queue). **Add new app buckets/queues/topics here.**
  - The `aws` CLI needs credentials even against floci, so floci's `environment` defaults `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY` to `test` — without them these scripts would fail on a checkout with no `.env`.
- **`mongodb`** mounts `compose/mongo/` at `/docker-entrypoint-initdb.d`, so `10-init.js` runs at container start for seeding test data; it is currently a commented-out placeholder. The API pings Mongo during FastAPI lifespan startup and exits if it is unreachable, so it depends on mongodb's healthcheck (`service_healthy`), not merely `service_started`.
- **`redis`** backs the UI's session cache. Under `NODE_ENV=development` the UI defaults to an in-memory cache, so redis is idle until the UI is run with production-like session config.
- **`cdp-uploader`** (`dependencies/cdp-uploader.yaml`) is the platform's file-upload service, on port 7337. Uploads land in `cdp-uploader-quarantine`, are scanned, and are copied to whichever destination bucket the initiating service named — here `rpa-ai-guidance-hub-source-docs`. `MOCK_VIRUS_SCAN_ENABLED` stubs out ClamAV (clean after 3s), so no scanner container is needed. Nothing consumes it yet; it is wired up ready.
  - Unlike the reference project, there is no `nginx-proxy` in front of it. That proxy exists to serve `uploader.*.sslip.io` virtual hosts, nothing addresses the uploader that way (both URL variables point straight at 7337), and it costs a bind-mount of the Docker socket.
- **`aice-entra-stub`** (`dependencies/aice-entra-stub.yaml`) is a stand-in for Entra ID on port 3010, always running like cdp-uploader but built from a pinned Git commit (its published image has no arm64 build), so the UI runs its real Entra sign-in locally. How the UI signs in (`AUTH_PROVIDER`, `ENTRA_*`) comes only from `.env`: **do not put stub values, or any sign-in defaults, in the compose files**. `.env.example` has the values that point the UI at the stub. Never mix the stub's authority host with a real secret: it would be sent to the stub. Its `PUBLIC_URL`, and the UI's `ENTRA_AUTHORITY_HOST`, is `http://entra-stub.localhost:3010`: browsers resolve `*.localhost` to loopback and the stub's network alias resolves it inside the network, so one URL works from both, with the same port published. Locally the UI uses `ENTRA_CLIENT_AUTH=secret` with the clients file's `not-a-secret`, as there is no STS.
- **CDP log view** (`dependencies/log-pipeline.yaml`, opt-in `logs` profile): `opensearch` + `opensearch-dashboards` + `log-pipeline`. `log-pipeline` (source in `compose/log-pipeline/`) reads the read-only Docker socket, tails every container in this compose project and runs each line through `@defra/cdp-log-pipeline`'s `createPipeline()`. It indexes the results into `cdp-logs` (with CDP's real mapping, read from the package), `cdp-broken-logs`, `cdp-audit-logs` and `cdp-log-pipeline-report` (the `--explain` output). It also provisions the Dashboards index patterns and saved searches on startup. The first time it follows a service it also creates a dashboard for it (`service-<name>`, CDP's per-service layout, Application Logs only; MongoDB logs are left out on purpose). Document ids hash container id + Docker timestamp + line, so re-reads are idempotent. To pick up CDP pipeline changes, bump the package version. Do not re-implement the pipeline here. The UI's `LOG_FORMAT` is `${LOG_FORMAT:-pino-pretty}`, so it can be switched to `ecs` for this.
- Every published port is bound to `127.0.0.1`, so nothing is reachable from the LAN.
- Image pinning follows the AICE Docker style guide: compose images are `image:tag@sha256:<digest>` (keep both when bumping), the log-pipeline Dockerfile is pinned to an exact tag and digest. A dependency with no suitable published image is built from a Git URL pinned to a full commit, with its version in a comment, and stays in `dependencies/`: it is not cloned into `repos/`. `scripts/check-unpinned-dependencies.sh` enforces the pinning. Dependabot updates the log-pipeline Dockerfile, its npm packages and the uv tooling, but not the compose images (it only discovers `compose*.y*ml` filenames, which the `dependencies/` and `service-compose/` files are not), so bump those by hand.
- One Docker network, `rpa-ai-guidance-hub`, shared by every service.
- Local AWS credentials are dummy values (`test`/`test`, region `eu-west-2`) — everything points at `floci`, not real AWS. Bedrock is the exception: `CLAUDE_SONNET_MODEL_CONFIG` needs a real inference-profile ARN to exercise the LLM.

## Port map

| Port  | Service              |
|-------|----------------------|
| 3000  | UI                   |
| 9229  | UI node inspector (`compose.debug.yaml` only) |
| 8085  | API                  |
| 8086  | search               |
| 4566  | floci (AWS)          |
| 27017 | mongodb              |
| 6379  | redis                |
| 7337  | cdp-uploader         |
| 3010  | aice-entra-stub      |
| 9200  | opensearch (`logs` profile) |
| 5601  | OpenSearch Dashboards (`logs` profile) |

## Configuration

- Runtime config comes from a `.env` file at the repo root (gitignored). Copy `.env.example` to `.env`. The UI needs it for its sign-in settings and session cookie password; most other variables have working defaults in the compose files via `${VAR:-default}`.
- The UI service hard-sets `CDP_ENVIRONMENT: local` (the UI will not start without it). Never put `PERF_TEST_SIGN_IN_ENABLED` or `PERF_TEST_SIGN_IN_SECRET` in `.env`: the UI refuses to start with either set outside CDP dev, test and perf-test.
- `.env` holds *host*-oriented values (e.g. `FLOCI_ENDPOINT_URL=http://localhost:4566`) for running a service directly on the host against dockerised dependencies. Compose interpolation reads `${VAR:-default}` from `.env` too, so the host value would win — container-oriented endpoints (`MONGO_URI`, `FLOCI_ENDPOINT_URL`, `AWS_ENDPOINT_URL`, `HOST`, `PORT`) are therefore **hard-set** in the service files, each with a comment saying why. `PORT` especially: a single shared `PORT` would collide between UI (3000) and API (8085).
- `compose.override.yaml` is a local, untracked file that makes `host.docker.internal` resolve on a native Docker engine (e.g. WSL2 without Docker Desktop).
- The UI service sets `API_BASE_URL`, `CDP_UPLOADER_BASE_URL`, `CDP_UPLOADER_BROWSER_URL` and `SOURCE_DOCS_S3_BUCKET`, but the UI consumes none of them yet — its convict schema validates with `allowed: 'strict'`, so each needs a matching entry in `src/config/config.js` first. The API likewise gets `SOURCE_DOCS_S3_BUCKET` with no `AppConfig` field to receive it.
- `uv run task update` checks out `main` in every repo. The API is currently on a feature branch; use `uv run task pull` if you want to stay on it.

## Conventions

- Python 3.13, managed with `uv`. Lint/format config is in `.ruff.toml` (88-col, double quotes, broad rule set including bandit `S` and mccabe complexity).
- All docker images are pinned as `image:tag@sha256:<digest>` — preserve both when bumping.
