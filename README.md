# Codex CLI Login & Phone Verification Troubleshooting Guide

![Scope](assets/badge-scope.svg)
![Platform](assets/badge-platform.svg)
![Status](assets/badge-verified.svg)
[![License](assets/badge-license.svg)](LICENSE)

> 一份面向开发者的 **Codex CLI 登录触发手机验证（Step-up Phone Verification）** 深度排查手册。涵盖 OAuth 2.0 回调链路分析、IP/ASN 风控评分机制、运营商号段识别原理（HLR / Line Type）以及免交互式登录的环境变量配置方案。

---

## 1. 触发机制：为什么 Codex CLI 登录会强制跳手机验证？

Codex CLI 默认采用 **OAuth 2.0 + PKCE** 交互式鉴权流程：本地 CLI 拉起浏览器访问认证端点，通过后回调至本地监听端口（如 `localhost:1455`）并写入凭证缓存。

当你在登录链路中被拦截并要求绑定/验证海外手机号时，本质上是 **边缘网关（Cloudflare）与 OpenAI 风控引擎（Risk Engine）** 联合触发了 `Step-up Verification`。核心评估维度如下：

| 评估维度 | 高风险特征（触发拦截） | 低风险基线（正常放行） |
| :--- | :--- | :--- |
| **出口网络与 ASN** | 机房数据中心 IP（AWS / GCP / DigitalOcean / Vultr 等高密度共享段），或存在 IPv4/IPv6 双栈分流导致地区漂移 | 纯净住宅/原生 ISP 出口，且 CLI 进程与浏览器完全走同一出口路由 |
| **会话与环境指纹** | 浏览器开启强拦截插件阻断人机校验（Turnstile / Arkose）、系统时钟偏差超过 30 秒导致 JWT 校验异常 | 原生无痕窗口、NTP 时钟同步、无残留过期 Token |
| **账号历史权重** | 新注册账号、无历史账单记录、短时间内跨国家/跨 ASN 频繁切换登录 | 稳定地区登录、已有正常消费或长期活跃记录 |
| **号码类型校验（HLR）** | 使用 VoIP 虚拟号（如部分 Google Voice / TextNow）或被高频滥用的公共接码池，在运营商查询层直接返回 `voip` / `abusive` | 实体运营商（MNO）分配的独立非虚拟号段，且国家代码与当前出口 IP 尽量一致 |

---

## 2. 一键环境自检（Pre-Flight Diagnostics）

在尝试重新验证或更换手机号之前，建议先在终端运行本仓库内置的零依赖自检脚本（全平台支持 **macOS / Linux / WSL2 / Windows PowerShell**），自动完成 **CLI 状态、代理与回环白名单、IPv4/ASN 风险、IPv6 泄漏、Cloudflare 边缘路由一致性、系统时钟偏移** 6 项诊断：

### macOS / Linux / WSL2

```bash
# 赋予执行权限（首次运行）
chmod +x scripts/check_env.sh

# 正常排查模式
./scripts/check_env.sh

# 脱敏模式（截图、录屏或提交 Issue 时自动隐藏真实 IP）
./scripts/check_env.sh --redact
```

### Windows（PowerShell 5.1 / PowerShell 7+）

```powershell
# 正常排查模式（自动检测 Windows 系统代理与终端代理分流）
powershell -ExecutionPolicy Bypass -File .\scripts\check_env.ps1

# 脱敏模式（截图、录屏或提交 Issue 时自动隐藏真实 IP 与代理凭据）
powershell -ExecutionPolicy Bypass -File .\scripts\check_env.ps1 -Redact
```

> 也可以直接前往右侧 **[Releases](https://github.com/betterzhu6-glitch/codex-login-troubleshooter/releases)** 页面下载独立脚本文件，无需安装 Git。

<details>
<summary><b>手动分步排查命令（若不方便运行脚本）</b></summary>

```bash
# 1. 检查当前终端的实际出口 IP、ASN 与归属地（确认是否与浏览器一致）
curl -s https://ipinfo.io/json | grep -E '"ip"|"country"|"org"'

# 2. 检测是否存在 IPv6 泄漏（双栈泄漏常导致风控判定地区异常）
curl -6 -s --max-time 3 https://ifconfig.co || echo "IPv6 disabled or unreachable (Good)"

# 3. 检查系统 UTC 时间是否准确（时钟偏移会导致 OAuth state / JWT 校验失败）
date -u

# 4. 排查终端代理环境变量与历史 Codex 配置冲突
env | grep -iE 'http_proxy|https_proxy|all_proxy|openai|codex'
ls -la ~/.codex/ 2>/dev/null || echo "No ~/.codex directory found"
```

</details>

**自检通过标准：**

* `ipinfo.io` 返回的 `country` 属于 OpenAI 支持的服务区，且 `org` 非高频滥用免费节点。
* 终端与浏览器的出口 IP 完全一致（若不一致，请开启代理客户端的 **TUN / 增强模式**，或显式导出 `HTTPS_PROXY` 并将 `localhost,127.0.0.1,::1` 加入 `NO_PROXY`）。

---

## 3. 分级排查与修复方案

### 方案 A：零成本清理与环境对齐（先排除误触发）

部分老账号触发验证是由本地过期会话或浏览器环境异常引起的，按顺序执行：

1. **清理本地残留凭证**：
   ```bash
   # macOS / Linux / WSL2：备份并移除旧的 OAuth 缓存，强制重新发起干净的 PKCE 流程
   mv ~/.codex/auth.json ~/.codex/auth.json.bak 2>/dev/null
   ```
   ```powershell
   # Windows PowerShell
   if (Test-Path "$HOME\.codex\auth.json") { Move-Item "$HOME\.codex\auth.json" "$HOME\.codex\auth.json.bak" -Force }
   ```

2. **统一路由出口**：关闭浏览器 WebRTC 泄漏，确保系统代理处于全局或 TUN 模式，避免“终端走直连、浏览器走代理”的分裂状态。
3. **使用纯净浏览器窗口**：新建 Chrome / Edge 无痕窗口（关闭所有广告拦截与指纹伪造插件），重新执行 `codex login`。

---

### 方案 B：手机号验证的合规选型标准

如果账号确实处于风控强制验证状态，必须完成一次有效短信核验。许多开发者反复失败的核心原因是**号段类型被风控网关直接拒收**。选择验证号码时需满足以下 3 项技术条件：

1. **拒绝 VoIP 与公共号池**：OpenAI 底层接入了运营商实时号段查询（Carrier Lookup），绝大多数免费接码网站和 VoIP 号码会被直接拦截并提示 `This phone number is not supported`。
2. **区号与出口 IP 尽量匹配**：优先选择与当前稳定出口 IP 所在地区一致（或同属主流支持区）的独立号码，降低二次风控概率。
3. **根据使用周期选择号码形态**：
   * **单次过验**：仅需完成首次账号激活或单次风控解锁，选择支持**未收码自动换号**的一次性独立通道。
   * **长期/高频切换设备**：若后续可能触发二次短信校验，建议选用 **30 天独享保留号码**，避免号码回收后无法复收验证码。

---

### 方案 C：解耦交互式登录——改用 API Token 模式直连

如果你只关心**立刻恢复 Codex 编码工作流**，不想在 ChatGPT 网页账号登录与手机验证上耗费时间，可以直接跳过 OAuth 交互登录，通过环境变量注入标准 API 凭证：

```bash
# macOS / Linux (临时生效，可写入 ~/.zshrc 或 ~/.bashrc)
export OPENAI_API_KEY="sk-your-api-key-here"
# 如使用自定义兼容网关，取消下方注释并填入对应 Endpoint
# export OPENAI_BASE_URL="https://your-endpoint/v1"
```

```powershell
# Windows PowerShell（当前会话生效；如需持久化可用 [Environment]::SetEnvironmentVariable）
$env:OPENAI_API_KEY = "sk-your-api-key-here"
# $env:OPENAI_BASE_URL = "https://your-endpoint/v1"
```

或在 `~/.codex/config.toml` 中持久化配置（具体字段以当前 Codex CLI 版本为准）：

```toml
model = "codex-mini-latest"
model_provider = "openai"

[model_providers.openai]
name = "OpenAI"
base_url = "https://api.openai.com/v1"
env_key = "OPENAI_API_KEY"
```

验证配置是否生效：

```bash
codex --version && echo "API Key length: ${#OPENAI_API_KEY}"
```

---

## 4. 常见报错速查表（Error Matrix）

| 现象 / 报错信息 | 底层原因 | 对应处理策略 |
| :--- | :--- | :--- |
| `Phone number is not supported` | 运营商查询判定为 VoIP 虚拟号或黑名单号段 | 更换实体 MNO 独立号段，切勿用同一号码高频重试 |
| 点击发送后一直收不到短信 | 当前出口 IP 已被限流（静默丢弃），或该号段被目标通道屏蔽 | 切换纯净出口 IP，等待 15 分钟后更换新号码重试 |
| 浏览器登录成功，终端卡死或报 `Connection Refused` | 代理拦截了 `localhost` / `127.0.0.1` 回环地址 | 在代理规则中将 `localhost, 127.0.0.1, ::1` 加入直连白名单（`NO_PROXY`） |
| `403 Forbidden` / `unsupported_country` | 终端未走代理，或 IPv6 流量绕过代理直连 | 参照第 2 节运行 `./scripts/check_env.sh` 排查路由并禁用 IPv6 泄漏 |

---

## 5. 附录：实测工具与扩展资源

<details>
<summary><b>点击展开：海外号码验证渠道与免登录 Codex API 替代方案（按需参考）</b></summary>

> **安全声明**：请勿在 GitHub Issue、公开社群或向任何第三方泄露你的账号密码、完整 `Session JSON`、`accessToken` 或短信验证码。所有凭据仅应在官方或受信任的 HTTPS 加密页面自行提交。

* **场景 1：手头没有海外实体卡，需要完成手机验证**
  * 可参考支持「一次性接码（未收到短信支持换号）」与「30 天独享号码」的自助核验服务，按需匹配国家号段完成验证：
  * 入口参考：[GOODSHOP 自助商城](https://goodshopit.online/) ｜ [CDK 自助核验与接码中心](https://redeem.goodshopit.online/)
* **场景 2：短期高强度编码，想跳过账号风控直接用 Codex**
  * 若不想折腾个人账号验证，可直接选用按 Token 计费的 Codex API 短期包（如 10M / 50M / 100M Token 规格），领取 Key 后按本文「方案 C」配置环境变量即可直接投入开发。

</details>

---

## Contributing & Feedback

如果你在特定系统环境（如 Windows / WSL2 / 远程 SSH / Docker 容器）下遇到新的登录回调报错，欢迎先运行脱敏自检脚本（`./scripts/check_env.sh --redact` 或 `.\scripts\check_env.ps1 -Redact`），将脱敏后的终端输出提交至 Issues，共同完善本排查手册。
