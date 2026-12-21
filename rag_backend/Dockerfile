FROM python:3.12-slim

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_NO_CACHE_DIR=1

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY . .
RUN chmod +x /app/docker-entrypoint.sh \
    && addgroup --system appuser \
    && adduser --system --ingroup appuser --no-create-home appuser \
    && chown -R appuser:appuser /app

USER appuser

# Cloud Run injects PORT. One uvicorn worker is correct here: the graph is
# async end to end, so concurrency comes from the event loop rather than
# processes (Cloud Run's --concurrency setting governs how many requests one
# instance accepts). The entrypoint writes FIREBASE_SERVICE_ACCOUNT_JSON to a
# credentials file when that secret is present (Fly.io); Cloud Run keeps using
# Application Default Credentials when it is not.
ENV PORT=8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
    CMD python -c "import os, urllib.request; urllib.request.urlopen(f'http://127.0.0.1:{os.environ.get(\"PORT\", \"8080\")}/health', timeout=4)"
CMD ["/app/docker-entrypoint.sh"]
