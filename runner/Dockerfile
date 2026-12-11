FROM ubuntu:24.04

ARG DEBIAN_FRONTEND=noninteractive
ARG RUNNER_VERSION=2.338.2

RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    ca-certificates \
    curl \
    git \
    gnupg \
    gzip \
    jq \
    python3 \
    python3-venv \
    tar \
    && mkdir -p -m 755 /etc/apt/keyrings \
    && curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
       -o /etc/apt/keyrings/githubcli-archive-keyring.gpg \
    && chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages/stable main" \
       > /etc/apt/sources.list.d/github-cli.list \
    && apt-get update && apt-get install -y --no-install-recommends gh \
    && rm -rf /var/lib/apt/lists/*

# Pre-bake oci-cli in a dedicated virtualenv to prevent 512MB runtime OOM spikes
RUN python3 -m venv /opt/oci-venv \
    && /opt/oci-venv/bin/pip install --no-cache-dir --upgrade pip \
    && /opt/oci-venv/bin/pip install --no-cache-dir oci-cli

# Install GitHub Actions Runner (pinned version avoids build-time GitHub API rate limits)
WORKDIR /opt/actions-runner
RUN curl -fsSL -o actions-runner.tar.gz \
      "https://github.com/actions/runner/releases/download/v${RUNNER_VERSION}/actions-runner-linux-x64-${RUNNER_VERSION}.tar.gz" \
    && tar xzf actions-runner.tar.gz \
    && rm -f actions-runner.tar.gz \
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
