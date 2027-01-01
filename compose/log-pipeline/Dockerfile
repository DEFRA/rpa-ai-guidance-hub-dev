FROM node:26.15.1-alpine@sha256:5f34ae846dc28d3666d2929d94301a3cf79ca946c36f467525ee869dfb171e33 AS base

WORKDIR /app
COPY .npmrc package.json package-lock.json ./
# --ignore-scripts: the package's postinstall only sets up husky for its own repo
RUN npm ci --omit=dev --ignore-scripts
COPY src ./src

# Root is needed to read the Docker socket, which is mounted read-only.
CMD ["node", "src/index.js"]
