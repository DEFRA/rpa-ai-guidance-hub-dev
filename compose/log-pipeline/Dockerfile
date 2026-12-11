FROM node:22.24.0-alpine@sha256:2dcba0c1231f6aeb65339ab6c76a46f4c1e5f697de5a48243abdcbf50edbc498 AS base

WORKDIR /app
COPY .npmrc package.json package-lock.json ./
# --ignore-scripts: the package's postinstall only sets up husky for its own repo
RUN npm ci --omit=dev --ignore-scripts
COPY src ./src

# Root is needed to read the Docker socket, which is mounted read-only.
CMD ["node", "src/index.js"]
