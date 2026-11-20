# 巴比达 / 神卓互联 内网穿透 —— Docker 镜像（非官方）

给[神卓互联·巴比达内网穿透](https://www.shenzhuohl.com/download.html)的 Linux 客户端套一层容器，构建后推到 **GHCR**，之后在 NAS / 服务器上 `docker pull` 就能用。

> ⚠️ 非官方项目。客户端二进制版权归江苏神卓网络科技有限公司，本仓库只是下载官方二进制并做容器化包装，不含反编译/破解。请用自己已付费/已注册的账号登录。若要公开分发镜像，请先确认符合其服务条款；个人自用建议把 GHCR package 设为私有。

---

## 0. 现状与前提

| 项 | 情况 |
| --- | --- |
| 官方是否提供 Docker 镜像 | **没有**，只提供 Windows 安装包 + Linux 裸二进制 + 群晖/飞牛应用 |
| 官方 Linux 下载地址 | `https://download.shenzhuohl.com/down/chuantou/linux/9.4.1/x86_64/shenzhuo`（来自[官方 Linux 教程](https://www.shenzhuohl.com/help/1/17912613429935980.html)） |
| 官方启动方式 | `./shenzhuo 账号 密码`（在 `/usr/local/shenzhuo` 目录下） |
| 本镜像默认平台 | `linux/amd64`（x86_64）；要 ARM 见第 6 节 |
| 构建位置 | **GitHub Actions**（本机没 Docker 也没关系，云端构建完直接拉到 GHCR） |

---

## 1. 一分钟上线：推到 GitHub，Actions 自动出镜像

### 1.1 建仓库并推代码

先把本目录 `babida-docker/` 改个名字（比如 `babida`），在 GitHub 上新建一个仓库（**可以是 Private**），然后：

> 没装 git？工作区里已经打好 `babida-docker-github.zip`（15 KB，纯代码、不含二进制），解压即得本目录（内含 `.github/workflows/`）。
```bash
cd babida-docker
git init
git add .
git commit -m "feat: babida client container"
git branch -M main
git remote add origin git@github.com:<你的用户名>/babida.git
git push -u origin main
```

没有 git / 不想装？在 GitHub 网页版仓库里用 **Add file → Create new file**，把这三个文件按同样路径贴进去即可（其余文件可选）：

- `Dockerfile`
- `docker-entrypoint.sh`
- `.github/workflows/build.yml`

### 1.2 等 CI 跑完

推上去后打开仓库 **Actions → build-and-push**，约 2–4 分钟完成（第一次构建要拉基础镜像）。

镜像会推到：

```
ghcr.io/<你的GitHub用户名>/babida:9.4.1
ghcr.io/<你的GitHub用户名>/babida:latest
```

> 用户名有大小写也会自动转小写，GHCR 强制小写。

### 1.3 让镜像"可以被拉取"

首次构建生成的 package 默认是 **私有** 的，直接 `docker pull` 会 `denied`。二选一：

- **想匿名拉（推荐给自用 NAS）**：GitHub → 你的头像 → **Packages** → `babida` → 右侧 **Package settings** → 底部 **Change visibility** → **Public**。
- **不想公开**：在要拉取的机器上先登录一次，用只读 token（Settings → Developer settings → Personal access tokens → 勾 `read:packages`）：

```bash
echo "<你的PAT>" | docker login ghcr.io -u <你的GitHub用户名> --password-stdin
```

### 1.4 验证拉取

```bash
docker pull ghcr.io/<你的GitHub用户名>/babida:9.4.1
docker run --rm ghcr.io/<你的GitHub用户名>/babida:9.4.1 --help
```

第二条应打印容器用法（账号密码说明），说明镜像可用。

---

## 2. 在 NAS / 服务器上跑起来

### 2.1 docker compose（推荐）

```bash
cp .env.example .env
vi .env          # 填 BABIDA_IMAGE、SHENZHUO_USER、SHENZHUO_PASS
chmod 600 .env
docker compose up -d
docker compose logs -f
```

`.env` 关键两行：

```ini
BABIDA_IMAGE=ghcr.io/<你的GitHub用户名>/babida:9.4.1
SHENZHUO_USER=18800000000
SHENZHUO_PASS=你的密码
```

### 2.2 docker run（不想用 compose）

```bash
docker run -d --name babida \
  --restart unless-stopped \
  --network host \
  -e SHENZHUO_USER=18800000000 \
  -e SHENZHUO_PASS=你的密码 \
  -v babida-data:/usr/local/shenzhuo \
  ghcr.io/<你的GitHub用户名>/babida:9.4.1

docker logs -f babida
```

**为什么要 `--network host`**：控制台里映射规则的目标地址是"客户端所在机器的 IP:端口"，用 host 网络时 `127.0.0.1:8080` 就是 NAS 本机的 8080。用默认 bridge 网络时，容器里的 `127.0.0.1` 是容器自己，映射会指向空，必须改成宿主机内网 IP（如 `192.168.1.10:8080`）。

---

## 3. 之后怎么用

1. 浏览器打开 [shenzhuohl.com](https://www.shenzhuohl.com/) 注册/登录控制台（客户端账号就是它）。
2. 控制台里 **新增映射**：选通道类型 → 填内网地址（host 网络下可直接 `127.0.0.1:端口`）→ 保存。
3. **映射变更后必须重启客户端才生效**：

```bash
docker restart babida      # 或 docker compose restart
```

4. 用控制台给出的域名/端口外网访问。

---

## 4. 自己机器上有 Docker 的话

```bash
# 直接构建（构建时会从官方地址下载二进制并校验 ELF）
docker build --build-arg SHENZHUO_VERSION=9.4.1 -t babida:9.4.1 .

# 推到自己的仓库
docker tag babida:9.4.1 ghcr.io/<你的用户名>/babida:9.4.1
docker push ghcr.io/<你的用户名>/babida:9.4.1

# Docker Hub
docker tag babida:9.4.1 <dockerhub用户名>/babida:9.4.1
docker push <dockerhub用户名>/babida:9.4.1

# 阿里云 ACR（国内 NAS 拉取最快）
docker login registry.cn-hangzhou.aliyuncs.com
docker tag babida:9.4.1 registry.cn-hangzhou.aliyuncs.com/<你的命名空间>/babida:9.4.1
docker push registry.cn-hangzhou.aliyuncs.com/<你的命名空间>/babida:9.4.1
```

镜像里不需要额外 `--build-arg` 就能工作；`SHENZHUO_SHA256` 只有在你想锁定二进制校验值时才传。

### 校验值（本次核实：2026-11-20 下载）

| 项 | 值 |
| --- | --- |
| URL | `https://download.shenzhuohl.com/down/chuantou/linux/9.4.1/x86_64/shenzhuo` |
| 大小 | 15,335,608 字节 |
| SHA256 | `b06c747213ed2283e0e2c47fdc8846c30d3c7f16d84d1b3964a3626eebe0d6c3` |
| 文件类型 | ELF 64-bit LSB executable, x86-64, **静态链接**（无 PT_INTERP，不依赖 libc.so.6） |
| 内含版本串 | `9.4.1` / `9.4.1.0` |

要看二进制具体信息：`docker run --rm --entrypoint ls ghcr.io/<你>/babida:9.4.1 -l /opt/shenzhuo`。

> 版本说明（已核实）：官网下载页上 Windows 已到 9.5.1，但 **Linux 只发布到 9.4.1**（`9.5.1 / 9.5.0 / 9.4.2 / 9.4` 的 Linux 目录全部 404），所以默认版本固定为 `9.4.1`。三个架构都有包：x86_64 (15.3 MB)、arm_64 (13.5 MB)、arm_32 (13.8 MB)。

---

## 5. 完全离线：导出镜像，U 盘搬到 NAS

适合 NAS 完全不出网、或 GHCR 拉不动的情况。

**在能上网的机器上：**

```bash
make build                # 或 make build-offline（先放 bin/shenzhuo）
make export               # 生成 dist/babida-9.4.1.tar.gz
```

**拷到 NAS 上：**

```bash
gunzip -c babida-9.4.1.tar.gz | docker load
docker images | grep babida
```

之后 `.env` 里的 `BABIDA_IMAGE` 写本地 tag 即可：`BABIDA_IMAGE=babida:9.4.1`。

离线构建时手动下二进制：

```bash
mkdir -p bin
wget -O bin/shenzhuo https://download.shenzhuohl.com/down/chuantou/linux/9.4.1/x86_64/shenzhuo
chmod +x bin/shenzhuo
docker build -f Dockerfile.offline -t babida:9.4.1 .
```

> 仓库里已经放了一份校验过的 `bin/shenzhuo`（x86_64 / 9.4.1 / 15,335,608 字节），所以 `make build-offline` 开箱即用。
> `bin/` 在 `.gitignore` 里，不会被提交到 Git 仓库（避免公开分发厂商二进制）；要随仓库带走就自己 `git add -f bin/shenzhuo`。

---

## 6. 架构：x86_64 之外

二进制地址里的架构目录：`x86_64` / `arm_64` / `arm_32`。Dockerfile 会自动按 `TARGETARCH` 映射（`amd64→x86_64`、`arm64→arm_64`、`arm→arm_32`）。

要 ARM64（树莓派、ARM NAS）：

```bash
# 本地
docker build --platform linux/arm64 -t babida:9.4.1-arm64 .
# 或 CI 里手动触发，platforms 填 linux/arm64
```

CI 手动触发：Actions → build-and-push → **Run workflow** → `platforms` 填 `linux/amd64,linux/arm64` 即出多架构镜像（`docker pull` 会自动选匹配架构）。compose 里的 `platform: linux/amd64` 记得一并删掉/改掉。

---

## 7. 参数速查

| 环境变量 | 默认 | 说明 |
| --- | --- | --- |
| `SHENZHUO_USER` | 无（必填） | 神卓账号 |
| `SHENZHUO_PASS` | 无（必填） | 密码（也接受 `SHENZHUO_PASSWORD`） |
| `SHENZHUO_RESTART` | `1` | 异常退出自动重启；`0` 关闭 |
| `SHENZHUO_RESTART_DELAY` | `10` | 重启间隔秒 |
| `SHENZHUO_HOME` | `/usr/local/shenzhuo` | 工作/持久化目录 |

也支持命令行位置参数（等价官方写法）：`docker run ... <镜像> 账号 密码`。

信号处理：容器收到 `SIGTERM` 会转成 `SIGINT`（`kill -2`）发给客户端，与官方 systemd 的 `ExecStop=/bin/kill -2` 一致，`docker stop` 能干净收尾。

---

## 8. 排错

| 现象 | 原因 / 处理 |
| --- | --- |
| 日志出现 `dial tcp 0.0.0.0:7500: connect: connection refused` + `登录服务器没成功` | 容器继承了宿主/Docker 守护进程的代理变量（客户端是 Go 程序，走 `net/http.ProxyFromEnvironment`）。`docker inspect babida --format '{{json .Config.Env}}'` 里能看到 `HTTP_PROXY=...:7500`。修法：`-e HTTP_PROXY= -e HTTPS_PROXY= -e ALL_PROXY= -e NO_PROXY=127.0.0.1,localhost`，本仓库的 compose 已内置清空 |
| CI 报 404 / 下载内容过小 | 官方换了版本目录。去[下载页](https://www.shenzhuohl.com/download.html)或[Linux 教程](https://www.shenzhuohl.com/help/1/17912613429935980.html)确认版本号，Run workflow 时把 `version` 改掉 |
| `denied` / `unauthorized` 拉镜像 | package 还是私有：改 Public，或 `docker login ghcr.io` 带 `read:packages` 的 PAT |
| `no matching manifest for linux/arm64` | 镜像只有 amd64；按第 6 节构建 arm64 |
| `WARNING: The requested image's platform (linux/amd64) does not match` | 在 ARM 机器上跑了 amd64 镜像（能跑但慢），改用 arm64 镜像 |
| 容器起来了但外网访问不通 | 先 `docker logs babida` 看是否登录成功；再确认映射已创建、且**重启过容器**；host 网络没生效就检查 `--network host` |
| 映射 127.0.0.1 不通 | 用了 bridge 网络，改成宿主机内网 IP 或 `--network host` |
| 账号密码正确仍登录失败 | 有的账号需要先在控制台绑定/开通套餐；也可能触发了异地登录限制，去控制台看设备列表 |
| 想升级版本 | 重新构建/拉新 tag，`docker compose up -d` 会换镜像；`babida-data` 卷保留状态 |

---

## 9. 想先试试现成的第三方镜像？

Docker Hub 上有别人早先打的（**未经验证、版本可能很旧，且含他人构建**，我只是搜到，不背书）：

- `lintreek/shenzhuo`（约 6.8k pulls）
- `wyfsxs/shenzhuo-client`

应急可以 `docker pull lintreek/shenzhuo` 看看，但长期还是建议用本仓库自己构建的镜像：版本可控、来源可查、CI 可复现。

---

## 10. 目录结构

```
.
├── Dockerfile              # 构建时下载官方二进制（自动按架构选目录）
├── Dockerfile.offline      # 用本地 bin/shenzhuo 构建（无外网构建机）
├── docker-entrypoint.sh    # 账号密码注入、SIGTERM→SIGINT、崩溃自动重启
├── docker-compose.yml      # host 网络 + 数据卷 + 日志轮转
├── .env.example            # 复制成 .env 填账号
├── Makefile                # build / push / export / load
├── bin/shenzhuo            # 已校验的官方 x86_64 二进制（15.3 MB，未提交 Git）
└── .github/workflows/build.yml   # Actions：构建并推 GHCR
```
