# PI + 飞书 Agent
# 基础镜像用 debian:bookworm（不是 slim）：官方 node linux-x64 需要 glibc，
# 同时要留下 apt 和一套排查命令。容器以 root 运行，根文件系统可写，
# 智能体可以执行 apt-get update && apt-get install -y <包名> 临时装工具。
# 这类安装写在容器可写层里，Pod 重建后消失。
#
# 构建上下文必须是本目录（里面有 node 与 ripgrep 压缩包）。
# 构建机访问不了 registry-1.docker.io，基础镜像默认走 DaoCloud 的 Docker Hub 镜像。
#   docker build -t pi-feishu-agent:latest .
# 换基础镜像：
#   docker build --build-arg BASE_IMAGE=其他仓库/library/debian:bookworm -t pi-feishu-agent:latest .
#
# 运行（/root/.pi 挂到 PVC，里面含 feishu-agent 配对状态、models.json、Pi 会话）：
#   docker run -d --name pi-feishu --restart unless-stopped \
#     -e PI_LLM_API_KEY='真实密钥' \
#     -v pi-data:/root/.pi \
#     -v /path/to/project:/workspace \
#     pi-feishu-agent:latest
#
# 容器启动日志会打印配对码。飞书里发送：/pair <配对码>
# 换第二套模型：
#   -e FEISHU_PI_PROVIDER=private-10-10-82-217 \
#   -e FEISHU_PI_MODEL=qwen3.8-flash-next-nvfp4-nvfp4
#
# Kubernetes 用同目录 helm/pi-feishu-agent。Secret 挂到 /etc/pi-secrets，
# 内含 models.json 与 config.json。配对结果仍写在 /root/.pi 的 PVC 上。

ARG BASE_IMAGE=docker.m.daocloud.io/library/debian:bookworm
FROM ${BASE_IMAGE}

ARG DEBIAN_MIRROR=mirrors.aliyun.com
ARG KUBECTL_VERSION=v1.37.3
ARG HELM_VERSION=v4.3.3

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    PATH="/opt/node-v22.19.0-linux-x64/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
    NODE_ENV=production \
    NPM_CONFIG_UPDATE_NOTIFIER=false \
    NPM_CONFIG_FUND=false \
    FEISHU_DOMAIN=feishu \
    FEISHU_PI_CWD=/workspace \
    FEISHU_PI_PROVIDER=private-10-10-1-168 \
    FEISHU_PI_MODEL=qwen4-35b \
    PI_FEISHU_AGENT_HOME=/root/.pi/agent/feishu-agent

RUN set -eux; \
    if [ -f /etc/apt/sources.list.d/debian.sources ]; then \
      sed -i \
        -e "s|deb.debian.org|${DEBIAN_MIRROR}|g" \
        -e "s|security.debian.org|${DEBIAN_MIRROR}|g" \
        /etc/apt/sources.list.d/debian.sources; \
    fi; \
    if [ -f /etc/apt/sources.list ]; then \
      sed -i \
        -e "s|deb.debian.org|${DEBIAN_MIRROR}|g" \
        -e "s|security.debian.org|${DEBIAN_MIRROR}|g" \
        /etc/apt/sources.list; \
    fi; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        apt-utils \
        bash \
        bind9-dnsutils \
        bzip2 \
        ca-certificates \
        curl \
        file \
        git \
        gnupg \
        gzip \
        htop \
        iproute2 \
        iputils-ping \
        jq \
        less \
        libatomic1 \
        libstdc++6 \
        lsof \
        net-tools \
        netcat-openbsd \
        openssh-client \
        openssl \
        procps \
        psmisc \
        python3 \
        rsync \
        strace \
        sudo \
        tar \
        tcpdump \
        inetutils-telnet \
        traceroute \
        tree \
        unzip \
        vim-tiny \
        wget \
        xz-utils \
        zip; \
    rm -rf /var/lib/apt/lists/*; \
    git config --system --add safe.directory '*'; \
    curl -fsSL --retry 3 --retry-delay 2 -o /usr/local/bin/kubectl "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/amd64/kubectl"; \
    chmod 755 /usr/local/bin/kubectl; \
    curl -fsSL --retry 2 --retry-delay 2 -o /tmp/helm.tgz "https://mirrors.huaweicloud.com/helm/${HELM_VERSION}/helm-${HELM_VERSION}-linux-amd64.tar.gz" \
      || curl -fsSL --retry 2 --retry-delay 2 -o /tmp/helm.tgz "https://get.helm.sh/helm-${HELM_VERSION}-linux-amd64.tar.gz"; \
    tar -C /tmp -xzf /tmp/helm.tgz; \
    install -m 0755 /tmp/linux-amd64/helm /usr/local/bin/helm; \
    rm -rf /tmp/helm.tgz /tmp/linux-amd64; \
    kubectl version --client; \
    helm version

ADD node-v22.19.0-linux-x64.tar.xz /opt/
ADD ripgrep-16.0.0-x86_64-unknown-linux-musl.tar.gz /tmp/ripgrep/

RUN ln -sfn /opt/node-v22.19.0-linux-x64/bin/node /usr/bin/node \
    && ln -sfn /opt/node-v22.19.0-linux-x64/bin/npm /usr/bin/npm \
    && ln -sfn /opt/node-v22.19.0-linux-x64/bin/npx /usr/bin/npx \
    && install -m 0755 /tmp/ripgrep/ripgrep-16.0.0-x86_64-unknown-linux-musl/rg /usr/local/bin/rg \
    && rm -rf /tmp/ripgrep \
    && npm config set registry https://registry.npmmirror.com \
    && npm install -g --ignore-scripts @earendil-works/pi-coding-agent@1.10.0 \
    && npm install -g pi-feishu-agent@0.2.1 \
    && ln -sfn /opt/node-v22.19.0-linux-x64/bin/pi /usr/bin/pi \
    && ln -sfn /opt/node-v22.19.0-linux-x64/bin/pi-feishu-agent /usr/bin/pi-feishu-agent \
    && npm cache clean --force \
    && rm -rf /root/.npm/_cacache /tmp/* \
    && node --version \
    && npm --version \
    && pi --version \
    && rg --version \
    && pi-feishu-agent --help >/dev/null

COPY seed/ /opt/pi-seed/
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 755 /usr/local/bin/entrypoint.sh

WORKDIR /workspace
VOLUME ["/root/.pi", "/workspace"]
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
