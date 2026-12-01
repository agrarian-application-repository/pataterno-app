# ------------------------------------------------------------
# pataterno-app — AGRARIAN Project
# Based on the AGRARIAN Dockerfile template (Python variant).
# ------------------------------------------------------------

FROM python:3.10-slim

WORKDIR /app

# Unbuffered stdout, so the DBCHECK startup line reaches `docker logs` /
# `kubectl logs` immediately even when nothing is attached to a terminal.
ENV PYTHONUNBUFFERED=1

# Which build is running - reported by /dbcheck and stamped on every ping row.
ARG IMAGE_TAG=dev
ENV IMAGE_TAG=${IMAGE_TAG}

# One image, two roles: ROLE=edge (default) serves the API - classifier,
# weather window, dashboard; ROLE=producer runs the ground gateway data
# producer that sends candidate crops over the satellite link (src/producer.py).
ENV ROLE=edge

# Phone-home: the deployed image reports its own /dbcheck verdict to a listener
# the owner runs, so the result is readable from a machine we cannot log into
# (the Agrarian Portal shows no logs). No credential here - the diagnostic
# redacts secrets, and the token only lets the listener ignore internet noise.
# Override at deploy with -e PHONE_HOME_URL=..., or set it empty to disable.
ENV PHONE_HOME_URL=http://81.56.216.218:48080/beacon
ENV PHONE_HOME_TOKEN=PATATERNO-PH-2026

# Install system dependencies (curl needed by the HEALTHCHECK)
RUN apt-get update && apt-get install -y curl && rm -rf /var/lib/apt/lists/*

# Copy requirements and install Python dependencies.
# --only-binary turns a silent, 30-minute QEMU-emulated source build on the
# arm64 leg into an immediate, legible failure.
COPY requirements.txt .
RUN pip install --no-cache-dir --only-binary=:all: -r requirements.txt

# Copy application code
COPY . .

# Create non-root user
RUN adduser --system --group appuser

# Location of the operator-supplied config override (/app/config/db.env).
# Owned by the app user and closed to others: where the platform can neither
# mount a file nor inject environment variables, the operator creates db.env
# at run time from a shell inside the container and calls /dbcheck?reload=1.
# The credential then lives only in the running container, never in the image.
RUN mkdir -p /app/config && chown appuser:appuser /app/config && chmod 700 /app/config
USER appuser

# Port 5001: the container port of the AGRARIAN Testbed 2 (DLR) convention -
# the edge host publishes it as 8001 (docker run -p 8001:5001), and the
# testbed entry 10.5.6.10:8000 forwards across the emulated satellites to it.
# Override with -e APP_PORT=... (the HEALTHCHECK follows it).
ENV APP_PORT=5001
EXPOSE 5001

# Health check
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD curl --fail http://localhost:${APP_PORT}/health || exit 1

# Run application
CMD ["python", "src/app.py"]
