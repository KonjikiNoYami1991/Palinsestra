# SPDX-License-Identifier: GPL-3.0-or-later
# Sidecar WorldLiveTV per il server. Da questa cartella:
#   docker build -t palinsestra-wltv .
FROM python:3-slim
RUN pip install --no-cache-dir "requests>=2.25"
WORKDIR /app
COPY wltv_resolver wltv_resolver
ENV PALINSESTRA_DATA_DIR=/data PYTHONUNBUFFERED=1
RUN mkdir /data && chown 1000:1000 /data
USER 1000:1000
# Niente VOLUME, come in server/Dockerfile: i dati in una cartella dell'host.
EXPOSE 8765
ENTRYPOINT ["python", "-m", "wltv_resolver", "serve", "--host", "0.0.0.0", "--port", "8765"]
