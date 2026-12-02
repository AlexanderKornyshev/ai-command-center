FROM node:24.16.0-bookworm-slim@sha256:2c87ef9bd3c6a3bd4b472b4bec2ce9d16354b0c574f736c476489d09f560a203
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev && install -d -m 0700 -o node -g node /data
COPY server.mjs store.mjs admin.mjs ./
USER node
ENV BURO_RELAY_DB=/data/relay.sqlite
EXPOSE 8080
CMD ["node", "server.mjs"]
