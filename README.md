# PI 飞书 Agent

把 PI 编程代理（`@earendil-works/pi-coding-agent`）接到飞书长连接上。仓库按职责分成三块：`images/` 做容器镜像，`helm/` 做 Kubernetes 安装，`docs/` 放本机文档。镜像里跑 `pi-feishu-agent`，图表把模型配置和飞书凭证放进 Secret，配对状态和工作目录放在持久卷上。

镜像内版本：Node 22.19.0、`@earendil-works/pi-coding-agent@1.10.0`、`pi-feishu-agent@0.2.1`、kubectl 1.37.3、Helm 4.3.3。图表版本 0.2.0。

## 目录

| 路径 | 作用 |
|---|---|
| `images/` | 镜像物料。构建上下文必须是这个目录，Node 和 ripgrep 压缩包在这里 |
| `images/README.md` | 镜像制作说明，含 Dockerfile 逐步解释 |
| `images/Dockerfile` | 镜像定义 |
| `images/entrypoint.sh` | 启动时合并配置、在集群内写 kubeconfig，再以前台方式运行飞书桥 |
| `images/seed/` | 没有挂载 Secret 时的回退配置。Kubernetes 安装不使用这里的密钥 |
| `helm/` | Helm 图表。`Chart.yaml`、`values.yaml`、`templates/` 直接放在这一层 |
| `docs/` | 本机文档，被 git 忽略 |

## 构建镜像

在能访问 Debian 基础镜像和 npm 的机器上：

```bash
cd images
docker build -t <仓库>/pi-feishu-agent:1.0.0 .
docker push <仓库>/pi-feishu-agent:1.0.0
```

构建机拉不到 Docker Hub 时，Dockerfile 默认使用 `docker.m.daocloud.io/library/debian:bookworm`。要换成别的基础镜像：

```bash
docker build --build-arg BASE_IMAGE=<仓库>/library/debian:bookworm -t <仓库>/pi-feishu-agent:1.0.0 .
```

## 配置

模型密钥和飞书凭证写在 `helm/values.yaml` 的 `models`、`feishuConfig` 里，安装时渲染成 Secret 的 `models.json`、`config.json`，挂到容器的 `/etc/pi-secrets`。不要把填好的密钥提交进仓库。

需要填写的项：

- `image.repository`、`image.tag`：上一步推送的镜像
- `models.providers.*.baseUrl`、`apiKey`，以及模型 `id`、`name`
- `feishuConfig.app_id`、`app_secret`、`pairing_code`
- `persistence.accessMode`、`workspace.persistence.accessMode`：例如 `ReadWriteOnce`
- 集群有特定 StorageClass 时，再填 `persistence.storageClass` 和 `workspace.persistence.storageClass`

默认用第一套模型：`FEISHU_PI_PROVIDER=private-10-10-1-168`，`FEISHU_PI_MODEL=qwen4-35b`。换第二套时改 `env` 里这两个变量，名称要和 `models.providers` 里的键、模型 `id` 一致。

已经有 Secret 时，设置 `existingSecret` 为它的名字。Secret 里必须有 `models.json` 和 `config.json` 两个键，图表不再创建 Secret。

## 安装

执行安装的账号要能创建 `ClusterRoleBinding`。图表默认把专用 ServiceAccount 绑到内置 `cluster-admin`。只要一个副本：飞书长连接和 `/root/.pi` 不能被多个 Pod 同时写。

```bash
helm upgrade --install pi-feishu helm \
  --namespace <namespace> --create-namespace \
  -f <本地填写过的 values 文件>
```

查看配对码：

```bash
kubectl -n <namespace> logs deploy/pi-feishu
```

在飞书里发送 `/pair <配对码>`。配对成功后程序会换一把新码，写在 `/root/.pi` 的数据卷里。之后以日志中的新码为准。升级 Secret 会重建 Pod 并换上新的凭证，已经配对的会话还在。

## 不用 Kubernetes 时

不挂 `/etc/pi-secrets` 时，启动脚本回退到镜像里的 `images/seed/`。种子文件里不要放真实密钥。模型密钥可以用环境变量 `PI_LLM_API_KEY`，飞书可以用 `FEISHU_APP_ID`、`FEISHU_APP_SECRET`。

```bash
docker run -d --name pi-feishu --restart unless-stopped \
  -e PI_LLM_API_KEY='真实密钥' \
  -e FEISHU_APP_ID='飞书 App ID' \
  -e FEISHU_APP_SECRET='飞书 App Secret' \
  -v pi-data:/root/.pi \
  -v /path/to/project:/workspace \
  <仓库>/pi-feishu-agent:1.0.0
```

容器日志里的配对码同样发到飞书：`/pair <配对码>`。

## 运行时注意

容器以 root 运行，根文件系统可写。里面有 kubectl、helm 和常用排查命令。临时安装的软件包在 Pod 重建后消失：

```bash
apt-get update && apt-get install -y <包名>
```

命名空间如果启用了 restricted Pod Security，这个 root 容器会被拒绝。
