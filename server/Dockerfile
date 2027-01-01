# SPDX-License-Identifier: GPL-3.0-or-later
# Image of Palinsestra Server (x64 and ARM64). From the root of the repository:
#   docker build -f server/Dockerfile -t palinsestra-server .
FROM dart:stable AS build
# SQLite is compiled from the source included in third_party/.
RUN apt-get update && apt-get install -y --no-install-recommends clang lld llvm \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY third_party/sqlite third_party/sqlite
COPY packages packages
COPY server server
WORKDIR /src/server
RUN dart pub get --enforce-lockfile && dart build cli -o /out

# The VPN component.
FROM golang:1.27 AS vpn
WORKDIR /src
COPY vpn/go.mod vpn/go.sum ./
RUN go mod download
COPY vpn ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags '-s -w' -o /palinsestra-vpn .

FROM debian:stable-slim
# To watch from the browser the formats it does not know.
RUN apt-get update && apt-get install -y --no-install-recommends ffmpeg && rm -rf /var/lib/apt/lists/*
COPY --from=build /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/
COPY --from=build /out/bundle /opt/palinsestra
COPY --from=vpn /palinsestra-vpn /opt/palinsestra/bin/
COPY LICENSE /opt/palinsestra/
COPY third_party/mpegts/LICENSE /opt/palinsestra/LICENSE.mpegts
COPY third_party/hls/LICENSE /opt/palinsestra/LICENSE.hls
COPY app/assets/licenses/shaka-player.LICENSE.txt /opt/palinsestra/LICENSE.shaka-player
# Which version it is (JSON, from install/server-docker.sh): the administration page shows it and
# says whether there is a new one. Without it, the server works just the same.
ARG PALINSESTRA_INSTALL=""
RUN if [ -n "$PALINSESTRA_INSTALL" ]; then printf '%s\n' "$PALINSESTRA_INSTALL" > /opt/palinsestra/install.json; fi
ENV PALINSESTRA_DATA_DIR=/data
# Non-root user; with compose it is changed with `user: PUID:PGID`.
RUN mkdir /data && chown 1000:1000 /data
USER 1000:1000
# No VOLUME: without a linked folder Docker would create a hidden volume, which gets forgotten in
# backups. The data go in a folder of the host: see docker-compose.yml.
EXPOSE 8750
HEALTHCHECK --interval=30s --timeout=8s --start-period=20s \
  CMD ["/opt/palinsestra/bin/palinsestra_server", "healthcheck"]
ENTRYPOINT ["/opt/palinsestra/bin/palinsestra_server"]
