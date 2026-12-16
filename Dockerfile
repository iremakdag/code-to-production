# syntax=docker/dockerfile:1

# ---------- Stage 1: build dependencies into an isolated virtualenv ----------
FROM python:3.13-slim AS builder

ENV PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"
WORKDIR /build

# Copy only the dependency list first so this layer is cached until requirements change
COPY requirements.txt .
RUN pip install -r requirements.txt

# ---------- Stage 2: minimal runtime image ----------
FROM python:3.13-slim AS runtime

# Commit SHA is injected by CI (--build-arg GIT_SHA=...) and exposed at /version and in metrics
ARG GIT_SHA=dev
ENV GIT_SHA=${GIT_SHA} \
    PATH="/opt/venv/bin:$PATH" \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

LABEL org.opencontainers.image.title="taskapi" \
      org.opencontainers.image.revision="${GIT_SHA}"

# Run as an unprivileged user (uid matches runAsUser in the Kubernetes deployment)
RUN useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin appuser

COPY --from=builder /opt/venv /opt/venv
WORKDIR /srv
COPY app/ ./app/

USER 10001
EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=2)"]

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
