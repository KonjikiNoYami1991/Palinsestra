# SPDX-License-Identifier: GPL-3.0-or-later
# WorldLiveTV sidecar for the server. From this folder:
#   docker build -t palinsestra-wltv .
FROM python:3-slim
RUN pip install --no-cache-dir "requests>=2.25"
WORKDIR /app
COPY wltv_resolver wltv_resolver
ENV PALINSESTRA_DATA_DIR=/data PYTHONUNBUFFERED=1
RUN mkdir /data && chown 1000:1000 /data
USER 1000:1000
# No VOLUME, as in server/Dockerfile: the data in a folder of the host.
EXPOSE 8765
ENTRYPOINT ["python", "-m", "wltv_resolver", "serve", "--host", "0.0.0.0", "--port", "8765"]
