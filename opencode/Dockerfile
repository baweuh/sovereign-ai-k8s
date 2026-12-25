FROM node:22.16.0-bookworm-slim

ARG OPENCODE_VERSION=1.19.6

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates git \
    && rm -rf /var/lib/apt/lists/* \
    && npm install --global "opencode-ai@${OPENCODE_VERSION}" \
    && npm cache clean --force \
    && groupmod --new-name opencode node \
    && usermod --login opencode --home /home/opencode --shell /bin/bash node \
    && mkdir -p /home/opencode /workspace \
    && chown -R 1000:1000 /home/opencode /workspace

USER 1000:1000
WORKDIR /workspace
EXPOSE 3000

CMD ["opencode", "web", "--hostname", "0.0.0.0", "--port", "3000"]
