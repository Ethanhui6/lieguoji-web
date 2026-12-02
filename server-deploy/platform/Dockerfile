FROM python:3.12-slim
WORKDIR /app
COPY server.py /app/server.py
COPY sync_hd_event_art.py /app/sync_hd_event_art.py
COPY event_art_sources.json /app/event_art_sources.json
COPY hotpack-v7-manifest.json /app/hotpack-v7-manifest.json
COPY hotpack-v6-manifest.json /app/hotpack-v6-manifest.json
RUN mkdir -p /data/saves /data/downloads /data/hotpack/EventScrolls
ENV LGJ_PLATFORM_PORT=8080 \
    LGJ_PLATFORM_DATA=/data \
    PYTHONUNBUFFERED=1
EXPOSE 8080/tcp
VOLUME ["/data"]
ENTRYPOINT ["python3", "/app/server.py"]
