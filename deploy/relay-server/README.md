# GemiNeko 统一 HTTPS 中转网关（VPS 部署）

零外部依赖 Node.js 透明中转服务 + Caddy 自动 HTTPS，部署到自己的海外 VPS 后，在 GemiNeko「设置 → 网络与解析 → 统一中转 / 代理地址」仅填写这一个地址与密钥，即可统一中转：

- TMDB 接口与海报
- Bangumi 时刻表、片库与封面
- 豆瓣片库与防盗链海报
- 标记 `useProxy: true` 的漫画/片源及图片
- GitHub 应用更新检查、SHA-256 清单与安装包流式下载

## 安全特性

- 强制要求 `RELAY_TOKEN`（常量时间校验 `X-Relay-Token`），拒绝无鉴权开放代理。
- 内置 DNS 预解析 + 私网/回环/链路本地/云元数据 IP 黑名单，防止 SSRF 与 DNS Rebinding。
- 仅放行 HTTP/HTTPS 的 80/443 端口；不跟随重定向，由客户端自行做跳转安全校验。
- 全程流式透传请求与响应，下载大安装包仅占用约 30 MB 内存。

## 一键部署（Docker + Caddy 自动 HTTPS，推荐）

1. 在域名解析后台把子域名（例如 `relay.example.com`）添加一条 `A` 记录指向你的 VPS 公网 IP，并确保 VPS 防火墙放行 `80` 和 `443` 端口。
2. 将本目录（`deploy/relay-server`）上传到 VPS，复制环境变量并填入域名与随机密钥：

```bash
cp .env.example .env
# 生成一个随机密钥（复制进 .env 的 RELAY_TOKEN）
openssl rand -hex 24
nano .env
```

3. 启动服务（Caddy 会自动申请并续签免费 HTTPS 证书）：

```bash
docker compose up -d
```

4. 在 GemiNeko 打开 **设置 → 网络与解析 → 统一中转 / 代理地址**：
   - 中转网关或代理地址填：`https://你的子域名`
   - 中转访问密钥填：`.env` 里的 `RELAY_TOKEN`
   - 点 **测试连接**，显示绿色延迟即部署成功。

## 裸机运行（无 Docker，自配 Nginx/Caddy）

需要 Node.js 20+：

```bash
RELAY_TOKEN="你的随机密钥" PORT=8787 BIND_HOST=127.0.0.1 node server.mjs
```

再用 Nginx / Caddy 将你的 HTTPS 域名反代到 `http://127.0.0.1:8787`（注意关闭大响应缓冲 `proxy_buffering off;` 以保证安装包流式下载）。
