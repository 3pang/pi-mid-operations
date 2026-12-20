# PI 飞书镜像制作物料包

本目录是制作 `pi-feishu-agent` 镜像所需的全部物料。镜像把 PI 编程代理（`@earendil-works/pi-coding-agent`）和飞书桥（`pi-feishu-agent`）装进 Debian 容器，启动后由 `entrypoint.sh` 合并配置并以前台方式跑飞书长连接。

构建上下文必须是本目录，因为 Node 和 ripgrep 压缩包就在这一层。

```bash
cd images
docker build -t pi-feishu-agent:latest .
```

镜像内版本：Node 22.19.0、`@earendil-works/pi-coding-agent@1.10.0`、`pi-feishu-agent@0.2.1`、kubectl 1.37.3、Helm 4.3.3。Helm 图表在仓库根目录的 `helm/`，版本 0.2.0。

---

## 物料清单

| 路径 | 是否打进镜像 | 作用 |
|---|---|---|
| `Dockerfile` | 构建定义 | 按步骤安装系统工具、Node、PI、飞书桥、kubectl、Helm |
| `entrypoint.sh` | 是，`/usr/local/bin/entrypoint.sh` | 启动时合并配置、在集群内写 kubeconfig，再以前台方式运行飞书桥 |
| `seed/` | 是，`/opt/pi-seed/` | 没有挂载 Secret 时的回退配置，以及启动时合并配置的脚本 |
| `seed/models.json` | 是 | 模型回退配置。不要放真实密钥 |
| `seed/feishu-config.json` | 是 | 飞书桥回退配置。不要放真实密钥 |
| `seed/apply-env.mjs` | 是 | 把 Secret、环境变量合并进 `/root/.pi` 里的落盘配置 |
| `node-v22.19.0-linux-x64.tar.xz` | 是，解压到 `/opt/` | Node 官方 linux-x64 包。构建时不从网上下载 |
| `ripgrep-16.0.0-x86_64-unknown-linux-musl.tar.gz` | 是，安装为 `/usr/local/bin/rg` | ripgrep 16.0.0 musl 静态包。构建时不从网上下载 |
| `.dockerignore` | 否 | 控制哪些文件进入构建上下文 |
| `README.md` | 否 | 本说明 |

Helm 图表在仓库根目录的 `helm/`，不放在本目录，也不参与 `docker build`。改过 `Dockerfile`、`entrypoint.sh` 或 `seed/` 之后必须重新构建镜像。只改 `helm/values.yaml` 时升级图表即可。

---

## 构建前检查

1. 本目录里要有这两个压缩包，文件名必须和 Dockerfile 里的 `ADD` 一致：
   - `node-v22.19.0-linux-x64.tar.xz`
   - `ripgrep-16.0.0-x86_64-unknown-linux-musl.tar.gz`
2. 构建机需要能访问：Debian 基础镜像、apt 镜像、`dl.k8s.io`、Helm 下载地址、`registry.npmmirror.com`。
3. 镜像按 **linux/amd64** 构建。kubectl、Node、ripgrep、Helm 都取的是 amd64 包。
4. 构建机拉不到 Docker Hub 时，Dockerfile 默认使用 `docker.m.daocloud.io/library/debian:bookworm`。

```bash
# 默认：DaoCloud 基础镜像 + 阿里云 apt 源
docker build -t <仓库>/pi-feishu-agent:1.0.0 .

# 换基础镜像
docker build --build-arg BASE_IMAGE=<仓库>/library/debian:bookworm -t <仓库>/pi-feishu-agent:1.0.0 .

# 换 apt 镜像
docker build --build-arg DEBIAN_MIRROR=mirrors.tuna.tsinghua.edu.cn -t <仓库>/pi-feishu-agent:1.0.0 .

docker push <仓库>/pi-feishu-agent:1.0.0
```

---

## Dockerfile 逐步说明

对应文件：本目录 `Dockerfile`。下面按文件中的指令顺序说明每一步做了什么。

### 1. 文件头注释（第 1–26 行）

注释说明了几件构建和运行时必须遵守的事：

- 基础镜像用完整的 `debian:bookworm`，不用 slim。官方 Node `linux-x64` 包依赖 glibc，同时镜像里要留下 `apt` 和排查命令。
- 容器以 root 运行，根文件系统可写。智能体可以临时执行 `apt-get update && apt-get install -y <包名>`。这些包装在容器可写层，Pod 重建后消失。
- 构建机访问不了 Docker Hub 时，默认走 DaoCloud 的镜像站。
- 运行时把 `/root/.pi` 挂到持久卷，里面有飞书配对状态、`models.json`、PI 会话。
- Kubernetes 用仓库根目录的 `helm/`。Secret 挂到 `/etc/pi-secrets`。

### 2. 基础镜像（第 28–29 行）

```dockerfile
ARG BASE_IMAGE=docker.m.daocloud.io/library/debian:bookworm
FROM ${BASE_IMAGE}
```

- `ARG BASE_IMAGE` 写在 `FROM` 之前，才能用在 `FROM` 里。
- 默认值是 DaoCloud 代理的 Debian 12（bookworm）。构建机拉不到 `registry-1.docker.io` 时仍能构建。
- 换成别的仓库：

```bash
docker build --build-arg BASE_IMAGE=<仓库>/library/debian:bookworm -t pi-feishu-agent:latest .
```

选完整 bookworm 的原因：

- Node 官方二进制是 glibc 动态链接，Alpine 跑不了这份包。
- slim 能跑 Node 和飞书桥，但后面要预装 kubectl、helm、排查命令，并允许容器内再 `apt-get install`。完整镜像自带 apt 和一套基础工具。

### 3. 构建参数（第 31–33 行）

```dockerfile
ARG DEBIAN_MIRROR=mirrors.aliyun.com
ARG KUBECTL_VERSION=v1.37.3
ARG HELM_VERSION=v4.3.3
```

这三项只在构建阶段生效，不会写进运行中的环境变量：

| 参数 | 默认值 | 作用 |
|---|---|---|
| `DEBIAN_MIRROR` | `mirrors.aliyun.com` | 替换 Debian 官方 apt 源，加快国内构建 |
| `KUBECTL_VERSION` | `v1.37.3` | 下载对应版本的 kubectl 二进制 |
| `HELM_VERSION` | `v4.3.3` | 下载对应版本的 Helm 二进制 |

构建时覆盖示例：

```bash
docker build --build-arg DEBIAN_MIRROR=mirrors.tuna.tsinghua.edu.cn -t pi-feishu-agent:latest .
```

### 4. 环境变量（第 35–45 行）

```dockerfile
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
```

这些变量会留在最终镜像里，容器启动后仍然有效。

| 变量 | 作用 |
|---|---|
| `DEBIAN_FRONTEND=noninteractive` | `apt-get install` 不弹出交互提问，适合无人值守构建 |
| `LANG=C.UTF-8` | 使用 UTF-8 区域设置，中文路径和日志不会乱码 |
| `PATH` | 把 Node 22.19.0 的 `bin` 放到最前面，后面的 `node`、`npm`、`pi`、`pi-feishu-agent` 都能直接找到 |
| `NODE_ENV=production` | Node 按生产模式运行 |
| `NPM_CONFIG_UPDATE_NOTIFIER=false` | 关掉 npm 的版本更新提示 |
| `NPM_CONFIG_FUND=false` | 关掉 npm 的捐助提示 |
| `FEISHU_DOMAIN=feishu` | 飞书桥连国内飞书（`feishu`），不是 Lark |
| `FEISHU_PI_CWD=/workspace` | PI 的工作目录。智能体读写代码都在这里 |
| `FEISHU_PI_PROVIDER=private-10-10-1-168` | 默认模型提供方，对应 `models.json` 里的 provider 键 |
| `FEISHU_PI_MODEL=qwen4-35b` | 默认模型 id |
| `PI_FEISHU_AGENT_HOME=/root/.pi/agent/feishu-agent` | 飞书桥自己的配置目录，配对码和白名单写在这里 |

换第二套模型时，运行容器或改 Helm 的 `env`：

```text
FEISHU_PI_PROVIDER=private-10-10-82-217
FEISHU_PI_MODEL=qwen3.8-flash-next-nvfp4-nvfp4
```

名称必须和 `models.json` 里的 provider 键、模型 `id` 一致。

### 5. 系统包、kubectl、Helm（第 47–110 行）

这一整段是一条 `RUN`，合成一层镜像。`set -eux` 的含义：

- `-e`：任意命令失败就立刻退出构建
- `-u`：用到未定义变量就失败
- `-x`：把实际执行的命令打印到构建日志，方便排查

#### 5.1 替换 apt 源（第 48–59 行）

Debian 12 可能用两种源文件格式：

- `/etc/apt/sources.list.d/debian.sources`（deb822 格式，bookworm 默认）
- `/etc/apt/sources.list`（传统一行一条）

脚本先判断文件是否存在，再把 `deb.debian.org` 和 `security.debian.org` 替换成 `DEBIAN_MIRROR`。这样 `apt-get update` 走国内镜像，构建更快、更稳。

#### 5.2 安装系统包（第 60–99 行）

```dockerfile
apt-get update;
apt-get install -y --no-install-recommends ...
```

- `apt-get update`：刷新软件包索引。
- `-y`：自动确认安装。
- `--no-install-recommends`：只装列出的包，不装推荐包，减小镜像体积。

各包装进去之后的用途：

| 包 | 提供的能力 |
|---|---|
| `apt-utils` | apt 相关工具，后续容器内再装包时更完整 |
| `bash` | 交互 shell。Debian 默认 `/bin/sh` 是 dash |
| `bind9-dnsutils` | `dig`、`nslookup`，查 DNS |
| `bzip2` | 解压 `.bz2` |
| `ca-certificates` | HTTPS 根证书。`curl` 访问 `dl.k8s.io`、npm、飞书都依赖它 |
| `curl` | 下载 kubectl、Helm，以及日常 HTTP 排查 |
| `file` | 识别文件类型 |
| `git` | 拉代码、看提交。PI 在工作目录里经常用到 |
| `gnupg` | 校验签名、处理密钥 |
| `gzip` | 解压 `.gz` |
| `htop` | 交互查看进程和资源 |
| `iproute2` | `ip`、`ss`，看网卡和连接 |
| `iputils-ping` | `ping` |
| `jq` | 处理 JSON。配置文件和接口返回都是 JSON |
| `less` | 分页查看日志和文件 |
| `libatomic1` | Node 官方二进制依赖的原子操作库 |
| `libstdc++6` | Node 官方二进制依赖的 C++ 运行库 |
| `lsof` | 查看进程打开了哪些文件和端口 |
| `net-tools` | `ifconfig`、`netstat` 等传统网络命令 |
| `netcat-openbsd` | `nc`，测端口通不通 |
| `openssh-client` | `ssh`、`scp` |
| `openssl` | 证书、哈希、TLS 排查 |
| `procps` | `ps`、`top`、`free` |
| `psmisc` | `killall`、`pstree`、`fuser` |
| `python3` | 临时脚本和排查 |
| `rsync` | 同步目录 |
| `strace` | 跟踪系统调用，查进程卡在哪 |
| `sudo` | 提权（当前进程已经是 root） |
| `tar` | 解压 tar 包。后面解 Helm 压缩包也用它 |
| `tcpdump` | 抓包 |
| `inetutils-telnet` | `telnet`，测 TCP 连通 |
| `traceroute` | 看路由路径 |
| `tree` | 树状列出目录 |
| `unzip` / `zip` | 处理 zip |
| `vim-tiny` | 容器内改文件 |
| `wget` | 另一种下载工具 |
| `xz-utils` | 解压 `.xz`。Node 压缩包是 `.tar.xz` |

#### 5.3 清理 apt 缓存（第 100 行）

```dockerfile
rm -rf /var/lib/apt/lists/*;
```

删掉 `apt-get update` 留下的索引，减小镜像体积。容器启动后如果要再装包，需要重新执行 `apt-get update`。

#### 5.4 Git 安全目录（第 101 行）

```dockerfile
git config --system --add safe.directory '*';
```

Git 2.35.2 之后，仓库目录属主和当前用户不一致时会拒绝操作。容器以 root 运行，挂载进来的 `/workspace` 经常是别的 uid。这条系统级配置允许在任意目录执行 git，避免智能体一进工作目录就报 `detected dubious ownership`。

#### 5.5 安装 kubectl（第 102–103 行）

```dockerfile
curl -fsSL --retry 3 --retry-delay 2 -o /usr/local/bin/kubectl \
  "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/amd64/kubectl";
chmod 755 /usr/local/bin/kubectl;
```

- 从 Kubernetes 官方发布地址下载 **linux/amd64** 的 kubectl。
- `-f`：HTTP 错误时失败；`-sS`：安静模式但仍显示错误；`-L`：跟随重定向。
- `--retry 3 --retry-delay 2`：失败最多再试 3 次，间隔 2 秒。
- 下载到 `/usr/local/bin/kubectl` 并加上可执行权限。

镜像按 amd64 构建。在 arm64 机器上需要改下载地址，并换对应架构的 Node、ripgrep 包。

#### 5.6 安装 Helm（第 104–108 行）

```dockerfile
curl ... -o /tmp/helm.tgz "https://mirrors.huaweicloud.com/helm/${HELM_VERSION}/helm-${HELM_VERSION}-linux-amd64.tar.gz" \
  || curl ... -o /tmp/helm.tgz "https://get.helm.sh/helm-${HELM_VERSION}-linux-amd64.tar.gz";
tar -C /tmp -xzf /tmp/helm.tgz;
install -m 0755 /tmp/linux-amd64/helm /usr/local/bin/helm;
rm -rf /tmp/helm.tgz /tmp/linux-amd64;
```

- 先从华为云 Helm 镜像下载。
- 失败后再走官方 `get.helm.sh`。
- 解压后把 `linux-amd64/helm` 安装到 `/usr/local/bin/helm`，权限 `0755`。
- 删掉临时压缩包和解压目录。

#### 5.7 构建期校验（第 109–110 行）

```dockerfile
kubectl version --client;
helm version
```

确认两个二进制能跑起来。版本不对或架构不匹配时，构建会在这里失败，避免做出一个“看起来成功、运行时命令不存在”的镜像。

### 6. 放入 Node 和 ripgrep 压缩包（第 112–113 行）

```dockerfile
ADD node-v22.19.0-linux-x64.tar.xz /opt/
ADD ripgrep-16.0.0-x86_64-unknown-linux-musl.tar.gz /tmp/ripgrep/
```

- `ADD` 遇到本地 `.tar` / `.tar.gz` / `.tar.xz` 会自动解压。
- Node 解压到 `/opt/`，得到 `/opt/node-v22.19.0-linux-x64/`。
- ripgrep 解压到 `/tmp/ripgrep/`，得到 `/tmp/ripgrep/ripgrep-16.0.0-x86_64-unknown-linux-musl/`。
- 这两个文件必须已经在构建上下文本目录里。构建过程不再从网上下载 Node 和 ripgrep。

ripgrep 选用 musl 静态包，不依赖容器里的 glibc 版本，拷到 `/usr/local/bin/rg` 就能跑。

### 7. 安装 PI 与飞书桥（第 115–131 行）

又是一条 `RUN`，把 Node 工具链和两个 npm 包装进同一层。

#### 7.1 把 Node 命令链到系统路径（第 115–117 行）

```dockerfile
ln -sfn /opt/node-v22.19.0-linux-x64/bin/node /usr/bin/node \
&& ln -sfn /opt/node-v22.19.0-linux-x64/bin/npm /usr/bin/npm \
&& ln -sfn /opt/node-v22.19.0-linux-x64/bin/npx /usr/bin/npx \
```

`ln -sfn`：

- `-s`：符号链接
- `-f`：目标已存在就覆盖
- `-n`：如果目标是指向目录的链接，按链接本身处理，不跟进去

这样即使某个脚本写死了 `/usr/bin/node`，也能找到这份 Node。`PATH` 里已经包含 Node 的 `bin`，链接是额外保险。

#### 7.2 安装 ripgrep（第 118–119 行）

```dockerfile
&& install -m 0755 /tmp/ripgrep/ripgrep-16.0.0-x86_64-unknown-linux-musl/rg /usr/local/bin/rg \
&& rm -rf /tmp/ripgrep \
```

把 `rg` 装到 `/usr/local/bin/rg`，权限可执行，然后删掉临时解压目录。PI 搜索代码时会调用 `rg`。

#### 7.3 配置 npm 源并全局安装（第 120–122 行）

```dockerfile
&& npm config set registry https://registry.npmmirror.com \
&& npm install -g --ignore-scripts @earendil-works/pi-coding-agent@1.10.0 \
&& npm install -g pi-feishu-agent@0.2.1 \
```

- npm 源改成 npmmirror，国内下载更快。
- `@earendil-works/pi-coding-agent@1.10.0`：PI 编程代理，安装后命令是 `pi`。
- `--ignore-scripts`：跳过该包的安装脚本。安装脚本默认还会再去下载一份 ripgrep；镜像已经用本地包装好了 `rg`，所以关掉，避免构建时再访问外网。
- `pi-feishu-agent@0.2.1`：飞书长连接桥。它把飞书消息交给 PI，再把回复发回飞书。

版本钉死，重建镜像时行为可重复。

#### 7.4 把 PI 命令链到系统路径（第 123–124 行）

```dockerfile
&& ln -sfn /opt/node-v22.19.0-linux-x64/bin/pi /usr/bin/pi \
&& ln -sfn /opt/node-v22.19.0-linux-x64/bin/pi-feishu-agent /usr/bin/pi-feishu-agent \
```

全局 npm 包装在 Node 目录的 `bin` 下。再链到 `/usr/bin`，和前面的 `node` 一样，方便脚本直接调用。

#### 7.5 清理 npm 缓存（第 125–126 行）

```dockerfile
&& npm cache clean --force \
&& rm -rf /root/.npm/_cacache /tmp/* \
```

删掉 npm 下载缓存和 `/tmp` 残留，减小最终镜像。

#### 7.6 构建期校验（第 127–131 行）

```dockerfile
&& node --version \
&& npm --version \
&& pi --version \
&& rg --version \
&& pi-feishu-agent --help >/dev/null
```

确认 Node、npm、PI、ripgrep、飞书桥都能执行。`pi-feishu-agent --help` 的输出丢掉，只关心退出码是否为 0。任一命令失败，整次构建失败。

### 8. 放入启动脚本和种子配置（第 133–135 行）

```dockerfile
COPY seed/ /opt/pi-seed/
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 755 /usr/local/bin/entrypoint.sh
```

- `seed/` 拷到 `/opt/pi-seed/`，里面有：
  - `models.json`：没有 Secret、也没有已有配置时的模型回退
  - `feishu-config.json`：飞书桥回退配置
  - `apply-env.mjs`：启动时把 Secret、环境变量合并进落盘配置
- `entrypoint.sh` 拷到 `/usr/local/bin/entrypoint.sh`，并加上可执行权限。

种子文件里不要放真实密钥。Kubernetes 安装以 Secret 为准，不依赖这里的密钥。

### 9. 工作目录、数据卷、入口（第 137–139 行）

```dockerfile
WORKDIR /workspace
VOLUME ["/root/.pi", "/workspace"]
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
```

#### `WORKDIR /workspace`

之后的进程默认当前目录是 `/workspace`。这和 `FEISHU_PI_CWD=/workspace` 一致。

#### `VOLUME ["/root/.pi", "/workspace"]`

声明两个挂载点：

| 路径 | 里面有什么 |
|---|---|
| `/root/.pi` | 飞书配对状态、轮换后的配对码、`models.json`、PI 会话 |
| `/workspace` | PI 的工作目录，智能体改代码的地方 |

`docker run` 时如果不 `-v`，Docker 会给这两个路径建匿名卷。Kubernetes 里由 Helm 把它们挂到 PVC。

#### `ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]`

容器主进程是启动脚本，脚本最后 `exec pi-feishu-agent`。飞书桥在前台跑，退出后由 Docker 的 `--restart` 或 Pod 的重启策略拉起来。镜像没有用 systemd。

### 10. 指令顺序一览

| 顺序 | 指令 | 这一步完成的事 |
|---|---|---|
| 1 | `ARG BASE_IMAGE` + `FROM` | 选定 Debian 12 基础镜像，默认 DaoCloud |
| 2 | `ARG DEBIAN_MIRROR` 等 | 声明 apt 镜像、kubectl 版本、Helm 版本 |
| 3 | `ENV` | 写入语言、PATH、npm、飞书桥、默认模型等运行环境 |
| 4 | `RUN` 系统准备 | 换 apt 源、装工具、装 kubectl/Helm、校验版本 |
| 5 | `ADD` Node / ripgrep | 把本地压缩包解压进镜像 |
| 6 | `RUN` 应用安装 | 链接 Node 命令、安装 `rg`、npm 全局安装 PI 和飞书桥、校验 |
| 7 | `COPY seed/` | 放入回退配置和 `apply-env.mjs` |
| 8 | `COPY entrypoint.sh` + `chmod` | 放入并授权启动脚本 |
| 9 | `WORKDIR` | 默认工作目录设为 `/workspace` |
| 10 | `VOLUME` | 声明 `/root/.pi` 和 `/workspace` 为数据卷 |
| 11 | `ENTRYPOINT` | 容器启动时执行 `entrypoint.sh` |

镜像里最终能直接用的命令：`node`、`npm`、`npx`、`pi`、`pi-feishu-agent`、`rg`、`kubectl`、`helm`，以及第 5.2 节列出的系统排查命令。

---

## 配套物料说明

### `.dockerignore`

当前内容是排除 `飞书与PI联动调试说明`。Node 压缩包、ripgrep 压缩包、`seed/`、`entrypoint.sh` 都要留在上下文里，所以没有被忽略。本 README 即使进入构建上下文，Dockerfile 也没有 `COPY` 它，不会打进镜像层。

### `entrypoint.sh`

Dockerfile 在构建期结束。容器真正跑起来时，入口脚本按这个顺序工作：

1. 创建 `/root/.pi/agent`、飞书配置目录、`/workspace`、`/root/.kube`。
2. 如果发现 Kubernetes ServiceAccount 令牌和 `KUBERNETES_SERVICE_HOST`，就写出 `/root/.kube/config`，让容器里的 `kubectl`、`helm` 走集群内身份。令牌用 `tokenFile` 引用，令牌轮换后仍能读到新值。
3. 没有 Secret、数据卷里也还没有配置时，从 `/opt/pi-seed/` 复制回退的 `models.json` 和 `config.json`。
4. 运行 `node /opt/pi-seed/apply-env.mjs`：
   - 有 `/etc/pi-secrets/models.json` 就用 Secret 里的模型定义，否则用数据卷里已有的文件。
   - 环境变量 `PI_LLM_API_KEY` 可以覆盖第一套模型的 `apiKey`。
   - 有 Secret 的 `config.json` 时，用 Secret 里的飞书 App ID / App Secret；数据卷里已经有的 `pairing_code`、`allowed_chat_ids`、`allowed_open_ids` 会保留。
   - `FEISHU_APP_ID`、`FEISHU_APP_SECRET` 可以再覆盖飞书凭证。
   - 把配对码打印到日志。
5. `exec pi-feishu-agent`，成为容器的 1 号进程。

在飞书里发送日志中的 `/pair <配对码>` 完成配对。配对成功后程序会换一把新码，写在 `/root/.pi` 里。

### `seed/`

没有挂 `/etc/pi-secrets` 时，启动脚本回退到这里的 json。Kubernetes 安装把真实配置放在 Secret 里，不使用种子文件中的密钥。`apply-env.mjs` 每次启动都会跑，负责把 Secret 和环境变量写进 PVC 上的配置文件。

Helm 图表不在本目录，在仓库根目录的 `helm/`。安装步骤见仓库根目录 `README.md`。

---

## 运行

不用 Kubernetes、也不挂 Secret 时：

```bash
docker run -d --name pi-feishu --restart unless-stopped \
  -e PI_LLM_API_KEY='真实密钥' \
  -e FEISHU_APP_ID='飞书 App ID' \
  -e FEISHU_APP_SECRET='飞书 App Secret' \
  -v pi-data:/root/.pi \
  -v /path/to/project:/workspace \
  pi-feishu-agent:latest
```

容器以 root 运行，根文件系统可写。临时安装的软件包在容器重建后消失：

```bash
apt-get update && apt-get install -y <包名>
```

命名空间如果启用了 restricted Pod Security，这个 root 容器会被拒绝。
