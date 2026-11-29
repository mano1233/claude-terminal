# An always-on Claude Code host: `claude remote-control` runs as a server so the
# Claude app on a phone can start sessions here, and ttyd serves one tmux session
# over HTTP for logins and as a fallback terminal.
FROM node:22-bookworm-slim

# Pinned. Upgrading is this line plus a VERSION bump (AGENTS.md).
# The in-app auto-updater is off: the CLI lives in the image, not on the volume,
# so an update would not survive a restart anyway. Bump it here instead.
ARG CLAUDE_CODE_VERSION=2.1.332

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      tmux tini \
      git openssh-client ca-certificates curl \
      jq ripgrep fd-find less nano vim procps python3 \
      unzip xz-utils file make dnsutils iputils-ping bash-completion \
 && ln -s /usr/bin/fdfind /usr/local/bin/fd \
 && rm -rf /var/lib/apt/lists/*

# Everything below comes from upstream release binaries, each pinned by version and
# by the arm64 checksum the project (or GitHub, for its release assets) publishes.
# arm64 only: the cluster is all arm64 SBCs. Bumping a tool is its two ARG lines.
ARG TARGETARCH
RUN [ "${TARGETARCH}" = arm64 ] || { echo "arm64 only; checksums are pinned for arm64" >&2; exit 1; }

# ttyd is not packaged in bookworm.
ARG TTYD_VERSION=1.7.7
ARG TTYD_SHA256=b38acadd89d1d396a0f5649aa52c539edbad07f4bc7348b27b4f4b7219dd4165
RUN curl -fsSL -o /usr/local/bin/ttyd "https://github.com/tsl0922/ttyd/releases/download/${TTYD_VERSION}/ttyd.aarch64" \
 && echo "${TTYD_SHA256}  /usr/local/bin/ttyd" | sha256sum -c - \
 && chmod 755 /usr/local/bin/ttyd

# GitHub CLI. Log in once with `gh auth login --web`; the token lands on the volume.
ARG GH_VERSION=2.106.0
ARG GH_SHA256=5e8a0c51e1a8345f36bd0b8bb88604b6a5388df16f3ab3e3b9b6d794fa223a67
RUN curl -fsSL -o /tmp/gh.tgz "https://github.com/cli/cli/releases/download/v${GH_VERSION}/gh_${GH_VERSION}_linux_arm64.tar.gz" \
 && echo "${GH_SHA256}  /tmp/gh.tgz" | sha256sum -c - \
 && tar -xzf /tmp/gh.tgz -C /tmp \
 && install -m 755 "/tmp/gh_${GH_VERSION}_linux_arm64/bin/gh" /usr/local/bin/gh \
 && rm -rf /tmp/gh.tgz "/tmp/gh_${GH_VERSION}_linux_arm64"

# kubectl matches the cluster's Kubernetes version (midgard machines.yaml). In the
# pod it uses the mounted ServiceAccount token, which midgard binds to `view`.
ARG KUBECTL_VERSION=1.35.10
ARG KUBECTL_SHA256=283f1be6a46b3695b625e25030106b8ffe18bd0d3a900f5b65c259ca407f04f5
RUN curl -fsSL -o /usr/local/bin/kubectl "https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/arm64/kubectl" \
 && echo "${KUBECTL_SHA256}  /usr/local/bin/kubectl" | sha256sum -c - \
 && chmod 755 /usr/local/bin/kubectl

ARG HELM_VERSION=4.3.2
ARG HELM_SHA256=df31cb61680ef728f82c770e5280dd565617bee6b039d37e85c677288be4bbb0
RUN curl -fsSL -o /tmp/helm.tgz "https://get.helm.sh/helm-v${HELM_VERSION}-linux-arm64.tar.gz" \
 && echo "${HELM_SHA256}  /tmp/helm.tgz" | sha256sum -c - \
 && tar -xzf /tmp/helm.tgz -C /tmp \
 && install -m 755 /tmp/linux-arm64/helm /usr/local/bin/helm \
 && rm -rf /tmp/helm.tgz /tmp/linux-arm64

# For `terraform fmt`/`validate` on midgard; plans and applies stay in its CI.
ARG TERRAFORM_VERSION=1.17.2
ARG TERRAFORM_SHA256=858e08c181a76b6b223e8c767a8e983922eebe2d062db949a2de66ce040c368c
RUN curl -fsSL -o /tmp/tf.zip "https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}/terraform_${TERRAFORM_VERSION}_linux_arm64.zip" \
 && echo "${TERRAFORM_SHA256}  /tmp/tf.zip" | sha256sum -c - \
 && unzip -q /tmp/tf.zip terraform -d /usr/local/bin \
 && chmod 755 /usr/local/bin/terraform \
 && rm /tmp/tf.zip

ARG YQ_VERSION=4.54.3
ARG YQ_SHA256=89f69310b61b68d1245065a1241d1fc843f7a36cd6103ffd77ad987613bd1b67
RUN curl -fsSL -o /usr/local/bin/yq "https://github.com/mikefarah/yq/releases/download/v${YQ_VERSION}/yq_linux_arm64" \
 && echo "${YQ_SHA256}  /usr/local/bin/yq" | sha256sum -c - \
 && chmod 755 /usr/local/bin/yq

# uv/uvx: runs Python MCP servers such as ha-mcp (`uvx ha-mcp`) and scripts.
ARG UV_VERSION=0.13.10
ARG UV_SHA256=14590f644805a6234ffe071154340669e38137f38e60aa9629690119704107d2
RUN curl -fsSL -o /tmp/uv.tgz "https://github.com/astral-sh/uv/releases/download/${UV_VERSION}/uv-aarch64-unknown-linux-gnu.tar.gz" \
 && echo "${UV_SHA256}  /tmp/uv.tgz" | sha256sum -c - \
 && tar -xzf /tmp/uv.tgz -C /tmp \
 && install -m 755 /tmp/uv-aarch64-unknown-linux-gnu/uv /tmp/uv-aarch64-unknown-linux-gnu/uvx /usr/local/bin/ \
 && rm -rf /tmp/uv.tgz /tmp/uv-aarch64-unknown-linux-gnu

RUN npm install -g "@anthropic-ai/claude-code@${CLAUDE_CODE_VERSION}" \
 && npm cache clean --force

# The base image's uid 1000 user, renamed. Its home is the PVC mount, so
# nothing is put there at build time -- the volume would hide it.
RUN groupmod -n claude node \
 && usermod -l claude -d /home/claude -s /bin/bash node \
 && mkdir -p /home/claude \
 && chown claude:claude /home/claude

COPY tmux.conf /etc/tmux.conf
COPY --chmod=755 entrypoint.sh /usr/local/bin/entrypoint.sh
COPY --chmod=755 remote-control-loop.sh /usr/local/bin/remote-control-loop.sh

USER claude
WORKDIR /home/claude

# CLAUDE_REMOTE_CONTROL_SESSION_NAME_PREFIX: sessions show up in the Claude app as
# "meerkat-..." instead of the pod's random hostname.
ENV HOME=/home/claude \
    LANG=C.UTF-8 \
    TERM=xterm-256color \
    SHELL=/bin/bash \
    DISABLE_AUTOUPDATER=1 \
    CLAUDE_REMOTE_CONTROL_SESSION_NAME_PREFIX=meerkat \
    UV_TOOL_BIN_DIR=/home/claude/.local/bin \
    PATH=/home/claude/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

EXPOSE 7681

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/entrypoint.sh"]
