#!/bin/bash

# aice-entra-stub's own AWS resources. These belong to the stub, not to the
# hub — put app buckets and queues in 10-setup-resources.sh instead.
#
# The stub reads its clients file as it starts, and will not start without
# it; the floci healthcheck it waits on comes after this script.

export AWS_REGION=eu-west-2
export AWS_DEFAULT_REGION=eu-west-2
export AWS_ACCESS_KEY_ID=test
export AWS_SECRET_ACCESS_KEY=test

echo "[INIT SCRIPT] Creating aice-entra-stub bucket and clients file" >&2

# The stub's clients file (its CLIENTS_S3_BUCKET, by its default name): the
# UI on http://localhost:3000, with the secret not-a-secret, and its users.
# compose/aice-entra-stub/clients.json, mounted by compose.yaml. To change the
# clients, edit it and restart floci; the stub reads it again within a minute.
aws s3 mb --endpoint-url=http://localhost:4566 s3://aice-entra-stub-clients || true
aws s3 cp --endpoint-url=http://localhost:4566 /etc/floci/seed/aice-entra-stub/clients.json s3://aice-entra-stub-clients/clients.json
