#!/bin/sh
set -eu

AGENT_DIR="/root/.pi/agent"
FEISHU_DIR="${PI_FEISHU_AGENT_HOME:-$AGENT_DIR/feishu-agent}"
WORK_DIR="${FEISHU_PI_CWD:-/workspace}"
SECRET_DIR="${PI_SECRET_DIR:-/etc/pi-secrets}"

mkdir -p "$AGENT_DIR" "$FEISHU_DIR" "$WORK_DIR" /root/.kube

SA_DIR=/var/run/secrets/kubernetes.io/serviceaccount
if [ -r "$SA_DIR/token" ] && [ -n "${KUBERNETES_SERVICE_HOST:-}" ]; then
  ns=$(cat "$SA_DIR/namespace")
  port=${KUBERNETES_SERVICE_PORT:-443}
  cat > /root/.kube/config <<EOF
apiVersion: v1
kind: Config
clusters:
- cluster:
    certificate-authority: ${SA_DIR}/ca.crt
    server: https://${KUBERNETES_SERVICE_HOST}:${port}
  name: in-cluster
contexts:
- context:
    cluster: in-cluster
    namespace: ${ns}
    user: pi-agent
  name: in-cluster
current-context: in-cluster
users:
- name: pi-agent
  user:
    tokenFile: ${SA_DIR}/token
EOF
  chmod 600 /root/.kube/config
  export KUBECONFIG=/root/.kube/config
fi

# Helm 把 Secret 挂在 /etc/pi-secrets。有这份文件时由 apply-env 写入 PVC。
# 没有 Secret 时才回退到镜像里的种子文件，避免空 PVC 启动失败。
if [ ! -s "$SECRET_DIR/models.json" ] && [ ! -s "$AGENT_DIR/models.json" ]; then
  cp /opt/pi-seed/models.json "$AGENT_DIR/models.json"
fi

if [ ! -s "$SECRET_DIR/config.json" ] && [ ! -s "$FEISHU_DIR/config.json" ]; then
  cp /opt/pi-seed/feishu-config.json "$FEISHU_DIR/config.json"
fi

node /opt/pi-seed/apply-env.mjs "$AGENT_DIR/models.json" "$FEISHU_DIR/config.json"

exec pi-feishu-agent "$@"
