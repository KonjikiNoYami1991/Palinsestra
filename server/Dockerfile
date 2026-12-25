# SPDX-License-Identifier: GPL-3.0-or-later
# Immagine di Palinsestra Server (x64 e ARM64). Dalla radice del repository:
#   docker build -f server/Dockerfile -t palinsestra-server .
FROM dart:stable AS build
# SQLite si compila dal sorgente incluso in third_party/.
RUN apt-get update && apt-get install -y --no-install-recommends clang lld llvm \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY third_party/sqlite third_party/sqlite
COPY packages packages
COPY server server
WORKDIR /src/server
RUN dart pub get --enforce-lockfile && dart build cli -o /out

FROM debian:stable-slim
COPY --from=build /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/
COPY --from=build /out/bundle /opt/palinsestra
COPY LICENSE /opt/palinsestra/
COPY third_party/mpegts/LICENSE /opt/palinsestra/LICENSE.mpegts
ENV PALINSESTRA_DATA_DIR=/data
# Utente non root; con compose si cambia con `user: PUID:PGID`.
RUN mkdir /data && chown 1000:1000 /data
USER 1000:1000
VOLUME /data
EXPOSE 8750
HEALTHCHECK --interval=30s --timeout=8s --start-period=20s \
  CMD ["/opt/palinsestra/bin/palinsestra_server", "healthcheck"]
ENTRYPOINT ["/opt/palinsestra/bin/palinsestra_server"]
