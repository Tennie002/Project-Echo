FROM python:3.11-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=off \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_ROOT_USER_ACTION=ignore

WORKDIR /app

# Install minimal system deps (build & runtime) then clean
RUN apt-get update \
    && apt-get install -y --no-install-recommends build-essential git ffmpeg \
    && rm -rf /var/lib/apt/lists/*

# Separate layers for better caching
COPY requirements.txt .
RUN pip install --upgrade pip setuptools wheel \
    && pip install -r requirements.txt

COPY app ./app

# Create non-root user
RUN useradd -u 1001 -m appuser \
    && chown -R appuser:appuser /app
USER appuser

ENV MAX_CONCURRENCY=2
EXPOSE 8000

LABEL org.opencontainers.image.source="https://github.com/Tennie002/Project-Echo" \
      org.opencontainers.image.title="echonet-api" \
      org.opencontainers.image.description="Baseline EchoNet FastAPI service" \
      org.opencontainers.image.licenses="Apache-2.0"

# Single worker for now; scale via K8s replicas / HPA
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
