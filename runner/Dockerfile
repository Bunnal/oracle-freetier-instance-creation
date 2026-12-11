FROM ubuntu:24.04

ARG DEBIAN_FRONTEND=noninteractive
ARG RUNNER_VERSION=2.338.2
ARG GH_VERSION=2.65.0

RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    ca-certificates \
    curl \
    git \
    gzip \
    jq \
    python3 \
    python3-venv \
    tar \
    && rm -rf /var/lib/apt/lists/*

# Install GitHub CLI (gh) directly from official release tarball (avoids external apt repo issues)
RUN curl -fsSL -o /tmp/gh.tar.gz \
      "https://github.com/cli/cli/releases/download/v${GH_VERSION}/gh_${GH_VERSION}_linux_amd64.tar.gz" \
    && tar -xzf /tmp/gh.tar.gz -C /tmp \
    && install -m 0755 "/tmp/gh_${GH_VERSION}_linux_amd64/bin/gh" /usr/local/bin/gh \
    && rm -rf /tmp/gh.tar.gz "/tmp/gh_${GH_VERSION}_linux_amd64"

# Pre-bake oci-cli in a dedicated virtualenv to prevent 512MB runtime OOM spikes
RUN python3 -m venv /opt/oci-venv \
    && /opt/oci-venv/bin/pip install --no-cache-dir --upgrade pip \
    && /opt/oci-venv/bin/pip install --no-cache-dir oci-cli \
    && ln -sf /opt/oci-venv/bin/oci /usr/local/bin/oci

# Install GitHub Actions Runner (pinned version avoids build-time GitHub API rate limits)
WORKDIR /opt/actions-runner
RUN curl -fsSL -o actions-runner.tar.gz \
      "https://github.com/actions/runner/releases/download/v${RUNNER_VERSION}/actions-runner-linux-x64-${RUNNER_VERSION}.tar.gz" \
    && tar xzf actions-runner.tar.gz \
    && rm -f actions-runner.tar.gz \
    && apt-get update \
    && ./bin/installdependencies.sh \
    && rm -rf /var/lib/apt/lists/*

RUN groupadd --gid 10001 runner \
    && useradd --uid 10001 --gid 10001 --create-home --shell /bin/bash runner \
    && chown -R runner:runner /opt/actions-runner /home/runner

COPY --chown=runner:runner health_server.py entrypoint.sh /opt/runner-control/
RUN chmod +x /opt/runner-control/entrypoint.sh /opt/runner-control/health_server.py

ENV PATH="/opt/oci-venv/bin:${PATH}" \
    PORT=10000 \
    RUNNER_WORK_DIR="/tmp/runner-work" \
    KEEPALIVE_MODE="job_only" \
    KEEPALIVE_INTERVAL_SECONDS=480

USER runner
WORKDIR /opt/actions-runner
EXPOSE 10000

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD curl -fsS "http://127.0.0.1:${PORT}/healthz" || exit 1

ENTRYPOINT ["/opt/runner-control/entrypoint.sh"]
