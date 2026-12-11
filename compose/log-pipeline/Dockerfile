FROM node:26.13.1-alpine@sha256:6bd9ab43c0ec0190ca7b2d193906cb8b7edf6e7f4afa43ddeccd6452710bffb5 AS base

WORKDIR /app
COPY .npmrc package.json package-lock.json ./
# --ignore-scripts: the package's postinstall only sets up husky for its own repo
RUN npm ci --omit=dev --ignore-scripts
COPY src ./src

# Root is needed to read the Docker socket, which is mounted read-only.
CMD ["node", "src/index.js"]
