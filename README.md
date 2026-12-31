# Codex CLI Login & Phone Verification Troubleshooting Guide

![Scope](assets/badge-scope.svg)
![Platform](assets/badge-platform.svg)
![Status](assets/badge-verified.svg)
[![License](assets/badge-license.svg)](LICENSE)

> 一份面向开发者的 **Codex CLI 登录触发手机验证（Step-up Phone Verification）** 深度排查手册。涵盖 OAuth 2.0 回调链路分析、IP/ASN 风控评分机制、运营商号段识别原理（HLR / Line Type）以及免交互式登录的环境变量配置方案。
>
> **快速导航**：[⚡ 一键环境自检脚本](#2-一键环境自检pre-flight-diagnostics) · [🔧 常见报错速查](#4-常见报错速查表error-matrix) · [🌐 在线文档页](https://betterzhu6-glitch.github.io/codex-login-troubleshooter/) · [📱 单次接码·渠道2](https://goodshopit.online/products/codex-phone-once-channel-2?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=top-nav-sms-ch2) · [🔒 30天保号](https://goodshopit.online/products/goodshop-openai-pingme-30d?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=top-nav-sms-30d) · [💰 Codex 全 6 档比价](https://betterzhu6-glitch.github.io/codex-cli-setup-and-billing-guide-zh/codex-recharge/) · [💳 Plus 本人直充](https://goodshopit.online/products/goodshop-gpt-plus-direct?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=top-nav-gpt-plus) · [📖 Codex 充值教程](https://gptwelfare.com/guides/codex-recharge/?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=top-nav-codex-guide) · [🧭 开源总站](https://betterzhu6-glitch.github.io/)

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

### 自检说明：为什么要先做环境自检？

很多人在 `codex login` 跳手机验证时反复失败（收不到短信、提示号段不支持、刚过验证又掉线），根因往往不是号码本身，而是**当前网络和本地环境处于高风控或路由分裂状态**。

在正式登录或发起手机短信验证前，先跑一遍本仓库内置的零依赖自检脚本，核心目的有两点：

1. **确保短信验证尽量一次成功**：提前排查受限地区、高危机房 ASN、路由分流和时钟偏移，避免触发风控静默丢码、反复重试导致风控升级或浪费验证机会。
2. **保障后续长期稳定使用 Codex**：提前对齐浏览器与终端的出口路由、配置 `localhost` 回环白名单并清理失效 `auth.json` 缓存，减少后续编码过程中频繁掉线或触发二次校验。

| 检测项 | 检测内容 | 异常时的典型后果 |
| :--- | :--- | :--- |
| **`[1/7]` CLI、`auth.json` 与 `config.toml`** | 检测 `codex` 版本、`auth.json` JSON 完整性及 `account_id`、`config.toml` 自定义覆盖 | 旧会话/损坏缓存导致登录死循环或 `missing chatgpt_account_id`，或覆盖项误走第三方 API |
| **`[2/7]` 本地回调端口 `1455` 占用** | 检测 `localhost:1455` 是否被残留进程占用并输出 PID | 浏览器授权完成但 CLI 报 `Address already in use` 或回调卡死 |
| **`[3/7]` 代理与环境变量** | 检查终端代理、`NO_PROXY` 回环白名单、Windows 系统代理（WinINET）与 `OPENAI_API_KEY` | 浏览器登录成功但终端回调 `Connection Refused`，或终端绕过代理直连 |
| **`[4/7]` 出口 IPv4 与 ASN** | 检测出口国家/地区、运营商 ASN 是否属于受限区或高密度机房段 | 触发 `403`、强制手机验证或短信被风控网关静默拦截 |
| **`[5/7]` IPv6 双栈泄漏** | 探测是否存在未走代理的直连 IPv6 出口 | IPv4/IPv6 归属地冲突，引发地区异常漂移 |
| **`[6/7]` OpenAI 边缘网关** | 实测 `chatgpt.com/cdn-cgi/trace` 与 `auth.openai.com` 连通性及路由一致性 | 代理分流规则不一致导致发码失败，或 IP 被 Cloudflare WAF 拦截（403） |
| **`[7/7]` 系统时钟偏移** | 对比本机与 OpenAI 服务端 UTC 时间差（阈值 ≤ 30 秒） | OAuth `state` / JWT 校验失败，验证通过后仍无法写入登录态 |

![Codex CLI 7 项深度自检脱敏运行效果（-Redact）](assets/demo-terminal-redacted.svg)

**结果判读与交互停留说明：**

* **`[通过]`**：符合低风控稳定基线。
* **`[警告]`**：基础连通正常，但存在风控或掉线隐患（如机房 IP、跨国路由分流、系统代理未同步），脚本会在文末自动生成 **`[针对性优化方案]`**，**建议先优化再发验证码**。
* **`[失败]`**：存在阻断项（受限地区、网络不通或时钟偏移过大），**请先按优化方案修复再尝试 `codex login`**。
* **界面自动保持与一键跳转**：标准模式运行结束后会自动保持结果界面，并提供交互菜单支持输入序号一键打开配套文档或核验入口（按 `Enter` 退出）；添加 `--redact` / `-Redact` 会自动隐藏真实 IP 与外部扩展链接（适合截图、录屏或提交 Issue）；自动化调用可加 `--no-pause` / `-NoPause` 跳过停留。

### macOS / Linux / WSL2

```bash
# 赋予执行权限（首次运行）
chmod +x scripts/check_env.sh

# 标准中文排查模式（输出针对性优化方案 + 保持界面与快捷跳转）
./scripts/check_env.sh

# 脱敏模式（截图、录屏或提交 Issue 时自动隐藏真实 IP 与外部扩展链接）
./scripts/check_env.sh --redact

# 自动化/无停留模式
./scripts/check_env.sh --redact --no-pause
```

### Windows（PowerShell 5.1 / PowerShell 7+）

```powershell
# 标准中文排查模式（自动检测 Windows 系统代理与路由分流，输出优化方案并保持界面）
powershell -ExecutionPolicy Bypass -File .\scripts\check_env.ps1

# 脱敏模式（截图、录屏或提交 Issue 时自动隐藏真实 IP、代理凭据与外部扩展链接）
powershell -ExecutionPolicy Bypass -File .\scripts\check_env.ps1 -Redact

# 自动化/无停留模式
powershell -ExecutionPolicy Bypass -File .\scripts\check_env.ps1 -Redact -NoPause
```

> 也可以直接前往右侧 **[Releases](https://github.com/betterzhu6-glitch/codex-login-troubleshooter/releases)** 页面下载独立脚本文件，无需安装 Git。Windows 下载 `check_env.ps1` 后，右键选择 **「使用 PowerShell 运行」**（首次如弹出“执行策略更改”提示，输入 `Y` 回车即可，仅对当前窗口临时生效），自检完毕会自动保持界面并支持一键跳转。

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
   * **单次过验**：仅需完成首次账号激活或单次风控解锁，选择支持**未收码自动换号**的一次性独立通道 → [核对 Codex 单次接码·渠道2（实时库存）](https://goodshopit.online/products/codex-phone-once-channel-2?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=planb-sms-ch2)。
   * **长期/高频切换设备**：若后续可能触发二次短信校验，建议选用 **30 天独享保留号码**，避免号码回收后无法复收验证码 → [核对 30 天独享保号（2条短信）](https://goodshopit.online/products/goodshop-openai-pingme-30d?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=planb-sms-30d)。

---

### 方案 C：解耦交互式登录——设备码授权（`--device-auth`）或 API Key 直连

如果你处于远程 SSH / WSL2 / 容器环境（无法回调 `localhost:1455`），可以先尝试官方设备码登录（需在 ChatGPT 网页设置 -> Security 中开启 Device Code Authorization）：

```bash
codex login --device-auth
```

如果你只关心**立刻恢复 Codex 编码工作流**，不想在 ChatGPT 网页账号登录与手机验证上耗费时间，可以直接跳过 OAuth 交互登录，通过环境变量或管道命令注入标准 API 凭证：

```bash
# macOS / Linux (临时生效，可写入 ~/.zshrc 或 ~/.bashrc)
export OPENAI_API_KEY="sk-your-api-key-here"
# 或通过管道直接完成 API Key 登录：
printenv OPENAI_API_KEY | codex login --with-api-key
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
| `This phone number is not supported` / `We couldn't verify your phone number` | 运营商查询（HLR）判定为 VoIP 虚拟号或黑名单公共号段 | 更换实体 MNO 独立非虚拟号段，切勿用同一号码高频重试 |
| 点击发送后一直收不到短信 / `Something went wrong` | 当前出口 IP 已被限流（静默丢弃），或浏览器与终端路由分裂 | 切换纯净出口 IP，等待 15 分钟后更换新号码并在无痕窗口重试 |
| `add-phone` 验证完成后仍反复循环回跳 | 浏览器与终端出口不一致，或系统时钟偏差导致 OAuth `state` 失效 | 运行 `./scripts/check_env.sh` 核对 `[6/7]` 路由一致性与 `[7/7]` NTP 时钟 |
| `Port 1455 already in use` / 浏览器登录成功但终端卡死 `Connection Refused` | `localhost:1455` 端口被残留进程占用，或代理拦截了回环地址 | 运行自检脚本 `[2/7]` 查出 PID 并结束残留进程，同时将 `localhost,127.0.0.1,::1` 加入 `NO_PROXY` |
| `missing chatgpt_account_id` / 登录死循环 | `~/.codex/auth.json` 凭证残缺或 JSON 损坏 | 按「方案 A」备份移走 `~/.codex/auth.json`，无痕窗口重新 `codex login` |
| `403 Forbidden` / `token endpoint returned status 403` / `unsupported_country` | 终端未走代理、代理 IP 被 WAF 拦截，或 IPv6 流量绕过代理直连 | 参照第 2 节运行自检脚本排查 `[4/7]`、`[5/7]`，关闭 IPv6 直连或切换 `--device-auth` / API Key 模式 |
| `fraud_guard` / HTTP `400` / `This phone number is already in use` | 触发 OpenAI 防滥用策略，或该号段近期被绑定过 | 更换纯净非机房住宅 IP，等待冷却期后换用未滥用独立号段在无痕窗口重试 |
| `Unable to locate the Codex CLI binary`（Windows 桌面端） | Codex Desktop 找不到全局 npm 安装的 `codex.exe` 路径 | 设置 `$env:CODEX_CLI_PATH` 显式指向 `codex.exe` 绝对路径（见下方 FAQ Q4） |
| 已开通 ChatGPT Plus 仍报 `insufficient_quota` | 终端或 `config.toml` 残留 `OPENAI_API_KEY` 导致误走 API 计费 | 清理环境变量或注释 `config.toml` 自定义覆盖，详见配套 [计费与环境变量排坑仓](https://github.com/betterzhu6-glitch/codex-cli-setup-and-billing-guide-zh) |

### 高频报错逐项 FAQ（2026 实测长尾问题）

#### Q1：浏览器登录成功，跳转 `http://localhost:1455/auth/callback` 报 `ERR_CONNECTION_REFUSED` 或超时怎么办？

常见于 **远程 SSH 服务器、Docker 容器、WSL2 跨网络命名空间** 或代理未放行回环地址：
1. **优先改用设备码登录（免本地回调端口）**：运行 `codex login --device-auth`，在任意浏览器打开提示地址输入一次性代码即可。
2. **SSH 端口转发**：若必须在远端主机完成标准 OAuth 登录，先在本地建立端口映射再执行 `codex login`：
   ```bash
   ssh -L 1455:localhost:1455 user@your-remote-host
   ```
3. **本机端口占用与代理白名单**：运行本仓库自检脚本核对 `[2/7]`（结束占用 `1455` 端口的残留进程）与 `[3/7]`（确保 `NO_PROXY="localhost,127.0.0.1,::1"`）。
4. **多设备迁移 `auth.json`**：若已在另一台正常机器登录成功，可直接将 `~/.codex/auth.json` 安全同步到目标机器相同路径（请勿公开分享该文件）。

#### Q2：终端报 `token endpoint returned status 403` 或登录一直卡死怎么办？

说明终端发起的 Token 换取请求被 Cloudflare WAF 拦截或走了国内直连：
- Windows 用户常见原因是只开了系统代理（WinINET）而终端未继承，开启代理客户端 **TUN 模式** 或显式设置 `$env:HTTPS_PROXY` 即可。
- 若更换节点后仍报 403，可用 `printenv OPENAI_API_KEY | codex login --with-api-key` 直接切换 API Key 模式恢复工作流。

#### Q3：`add-phone` 提示 `fraud_guard`、`This phone number is not supported` 或 `already in use` 怎么办？

- **不要在同一 IP 下反复点发送验证码**：高频重试会触发静默限流（前端无报错但永远收不到短信）。
- 先运行 `./scripts/check_env.sh` 或 `.\scripts\check_env.ps1` 确认 `[4/7]` 非高危共享机房 ASN、`[5/7]` 无 IPv6 泄漏、`[6/7]` 无跨国路由分流，再使用 Chrome/Edge 无痕窗口与独立非 VoIP 号段完成一次验证。

#### Q4：Windows Codex 桌面端报 `Unable to locate the Codex CLI binary` 怎么解决？

桌面端未能自动定位 npm 全局目录中的原生二进制文件，在 PowerShell 中指定路径（按实际用户名替换 `<YourUser>`）：

```powershell
$env:CODEX_CLI_PATH = "$env:APPDATA\npm\node_modules\@openai\codex\node_modules\@openai\codex-win32-x64\vendor\x86_64-pc-windows-msvc\codex\codex.exe"
```

---

## 5. 附录：实测工具与扩展资源

> **安全声明**：请勿在 GitHub Issue、公开社群或向任何第三方泄露你的账号密码、完整 `Session JSON`、`accessToken` 或短信验证码。所有凭据仅应在官方或受信任的 HTTPS 加密页面自行提交；以下第三方入口的实时价格、库存与售后说明请以实际商品页为准。

| 你的当前场景 | 推荐入口（按需参考） | 说明 |
| :--- | :--- | :--- |
| **卡在 `add-phone` 首次过验证**（无海外实体卡） | [Codex 手机验证｜单次接码 · 渠道2](https://goodshopit.online/products/codex-phone-once-channel-2?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=appendix-sms-ch2) | 非虚拟号独立通道，适合单次过验（支持未收码换号） |
| **需要换设备 / 二次复收验证码** | [Codex / OpenAI 30 天独享接码（2 条短信）](https://goodshopit.online/products/goodshop-openai-pingme-30d?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=appendix-sms-30d) | 30 天周期内保留号码，减少二次校验失联风险 |
| **不想折腾账号验证，直接用 API 编码** | [Codex API 10M Token 短期包](https://goodshopit.online/products/goodshop-prodseller-codex10m?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=appendix-codex-api10m) | 领取 Key 后按本文「方案 C」配置环境变量即可直连 |
| **开通 ChatGPT Plus 或补充 Codex 点数** | [ChatGPT Plus 本人账号直充](https://goodshopit.online/products/goodshop-gpt-plus-direct?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=appendix-gpt-plus) ｜ [Codex 250 点数加购](https://goodshopit.online/products/goodshop-gpt-credit250-direct?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=appendix-codex-credit250) | 免提供密码；Plus 周期内配额触顶可按需叠加 250 / 500 点 |
| **浏览全部 GPT / Codex 方案与博客说明** | [GPT & Codex 充值分类页](https://goodshopit.online/categories/gpt-recharge?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=appendix-shop-cat) ｜ [GoodShopit 自助商城](https://goodshopit.online/?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=appendix-shop-home) | 查看实时价格、库存状态及兑换中心指引 |

---

## 延伸阅读与配套工具

- **Codex 怎么充值（订阅 / 点数 / API 全景对比）**：[Codex 怎么充值？2026 Plus/Pro 订阅、点数加购与 API 完整教程（AI 福利站）](https://gptwelfare.com/guides/codex-recharge/?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=footer-codex-recharge)
- **GPT 怎么充值（官方路径与渠道排查）**：[GPT 怎么充值？ChatGPT Plus 开通与 OpenAI API 排查教程（AI 福利站）](https://gptwelfare.com/guides/gpt-recharge/?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=footer-gpt-recharge)
- **Codex 免费福利与短信接码实操**：[Codex 福利教程与短信接码指南（AI 福利站）](https://gptwelfare.com/guides/codex-welfare-sms-guide/?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=footer-codex-sms)
- **OpenAI / Codex / Google 通用接码排查**：[手机短信接码避坑指南（AI 福利站）](https://gptwelfare.com/guides/sms-verification-guide/?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=footer-sms-guide)
- **Codex 入门与选购指南**：[Codex 入门教程（GoodShopit）](https://goodshopit.online/blog/codex-getting-started?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=footer-codex-started) ｜ [GPT 充值方式与商品区别（GoodShopit）](https://goodshopit.online/blog/gpt-recharge-options?utm_source=github&utm_medium=readme&utm_campaign=codex-login-troubleshooter&utm_content=footer-gpt-options)
- **三合一 AI CLI 环境体检工具（Codex / Claude Code / Gemini CLI）**：[betterzhu6-glitch/ai-cli-env-doctor](https://github.com/betterzhu6-glitch/ai-cli-env-doctor)
- **环境变量冲突与计费速查脚本**：[betterzhu6-glitch/codex-cli-setup-and-billing-guide-zh](https://github.com/betterzhu6-glitch/codex-cli-setup-and-billing-guide-zh)
- **社区实操图文专栏（知乎 / 腾讯云 / CSDN / 掘金）**：[知乎：2026 国内 GPT 怎么充值不踩坑](https://zhuanlan.zhihu.com/p/2119950981580571862) ｜ [知乎：Plus 与 Codex 计费拆解](https://zhuanlan.zhihu.com/p/2117437100450752411) ｜ [知乎问答：Codex 充值排坑](https://www.zhihu.com/question/2031458671385911868/answer/2118003820424848695) ｜ [腾讯云：Codex 过手机验证排查](https://cloud.tencent.com/developer/article/2815782) ｜ [腾讯云：GPT 充值与拒付排查](https://cloud.tencent.com/developer/article/2821724) ｜ [CSDN：AI CLI 401/403/429 排错全指南](https://blog.csdn.net/qq_60901210/article/details/173005885) ｜ [掘金：Codex CLI 429/1455 排查实测](https://juejin.cn/post/7723080415805112339)

---

## Contributing & Feedback

如果你在特定系统环境（如 Windows / WSL2 / 远程 SSH / Docker 容器）下遇到新的登录回调报错，欢迎先运行脱敏自检脚本（`./scripts/check_env.sh --redact` 或 `.\scripts\check_env.ps1 -Redact`），将脱敏后的终端输出提交至 Issues，共同完善本排查手册。
