#!/usr/bin/env bash
# ==============================================================================
# Codex CLI 登录与网络环境预检工具 (v1.3.0)
# 适用平台 : macOS / Linux / WSL2
# 自检目的 : 在执行 codex login 及手机短信验证前，提前排查网络与本地环境，
#            确保短信验证一次成功，并保障后续长期稳定使用 Codex CLI。
# 使用方式 : ./scripts/check_env.sh [--redact] [--no-pause]
#            --redact,   -r : 脱敏模式（隐藏真实 IP 与外部扩展链接，适合录屏/提 Issue）
#            --no-pause, -n : 跳过结束停留与交互菜单（适合自动化脚本调用）
# ==============================================================================

set -uo pipefail

# ----------------------------- 参数解析 ---------------------------------------
REDACT=false
NO_PAUSE=false
for arg in "$@"; do
  case "$arg" in
    --redact|-r) REDACT=true ;;
    --no-pause|-n) NO_PAUSE=true ;;
    --help|-h)
      echo "用法: $0 [--redact] [--no-pause]"
      echo "  --redact,   -r   脱敏模式（自动隐藏真实 IP 与外部扩展链接，方便录屏/提 Issue）"
      echo "  --no-pause, -n   运行结束后直接退出，不保持界面（适合自动化脚本）"
      echo ""
      echo "自检目的:"
      echo "  在执行 codex login 和海外手机短信验证前排查风控隐患，提高一次验证通过率，"
      echo "  并保障后续日常编码使用 Codex CLI 的长期稳定性。"
      exit 0
      ;;
    *)
      echo "未知参数: $arg" >&2
      echo "用法: $0 [--redact] [--no-pause]" >&2
      exit 1
      ;;
  esac
done

PASS_COUNT=0
WARN_COUNT=0
FAIL_COUNT=0
FIX_HINTS=()

UTM_BASE="utm_source=github&utm_medium=script_menu&utm_campaign=codex-login-troubleshooter"
SMS_ONCE_URL="https://goodshopit.online/products/codex-phone-once-channel-2?${UTM_BASE}&utm_content=menu-sms-ch2"
SMS_30D_URL="https://goodshopit.online/products/goodshop-openai-pingme-30d?${UTM_BASE}&utm_content=menu-sms-30d"
PLUS_DIRECT_URL="https://goodshopit.online/products/goodshop-gpt-plus-direct?${UTM_BASE}&utm_content=menu-gpt-plus"
CODEX_API_URL="https://goodshopit.online/products/goodshop-prodseller-codex10m?${UTM_BASE}&utm_content=menu-codex-api10m"
SHOP_CAT_URL="https://goodshopit.online/categories/gpt-recharge?${UTM_BASE}&utm_content=menu-shop-cat"
GUIDE_URL="https://gptwelfare.com/guides/codex-recharge/?${UTM_BASE}&utm_content=menu-codex-guide"
REPO_URL="https://github.com/betterzhu6-glitch/codex-login-troubleshooter"

# ----------------------------- 终端配色 ---------------------------------------
if [[ -t 1 ]] && [[ -z "${NO_COLOR:-}" ]]; then
  C_RESET=$'\033[0m'
  C_BOLD=$'\033[1m'
  C_DIM=$'\033[2m'
  C_RED=$'\033[0;31m'
  C_GREEN=$'\033[0;32m'
  C_YELLOW=$'\033[0;33m'
  C_CYAN=$'\033[0;36m'
else
  C_RESET='' C_BOLD='' C_DIM='' C_RED='' C_GREEN='' C_YELLOW='' C_CYAN=''
fi

# ----------------------------- 辅助函数 ---------------------------------------
add_fix_hint() {
  local hint="$1"
  local existing
  for existing in "${FIX_HINTS[@]+"${FIX_HINTS[@]}"}"; do
    if [[ "$existing" == "$hint" ]]; then
      return
    fi
  done
  FIX_HINTS+=("$hint")
}

print_banner() {
  local redact_label="未开启（标准模式）"
  if [[ "$REDACT" == true ]]; then
    redact_label="已开启（录屏/截图脱敏）"
  fi
  printf '%s%s' "$C_CYAN" "$C_BOLD"
  echo "======================================================================"
  echo "     Codex CLI 登录与网络环境自检工具 (v1.3.0 · Unix/WSL2)"
  echo "======================================================================"
  printf '%s' "$C_RESET"
  printf '%s系统: %s | UTC时间: %s | 脱敏模式: %s%s\n\n' \
    "$C_DIM" "$(uname -s) $(uname -m)" "$(date -u '+%Y-%m-%d %H:%M:%S')" "$redact_label" "$C_RESET"
  printf '%s%s[自检说明]%s\n' "$C_CYAN" "$C_BOLD" "$C_RESET"
  echo "  目的：在执行 codex login 及手机短信验证前，先确认网络与本地环境稳定，"
  echo "        避免因 IP 风控、代理分流、IPv6 泄漏或时钟偏差导致收不到码或反复验证，"
  echo "        确保【短信验证一次成功】并保障【后续长期稳定使用 Codex CLI】。"
  printf '%s  判读：[通过] 符合低风控基线 | [警告] 可用但易触发风控/丢码 | [失败] 需先修复再登录%s\n' "$C_DIM" "$C_RESET"
}

section() {
  printf '\n%s%s[%s] %s%s\n' "$C_CYAN" "$C_BOLD" "$1" "$2" "$C_RESET"
  printf '%s----------------------------------------------------------------------%s\n' "$C_DIM" "$C_RESET"
}

ok()   { PASS_COUNT=$((PASS_COUNT + 1)); printf '  %s[通过]%s %s\n' "$C_GREEN" "$C_RESET" "$1"; }
warn() { WARN_COUNT=$((WARN_COUNT + 1)); printf '  %s[警告]%s %s\n' "$C_YELLOW" "$C_RESET" "$1"; }
fail() { FAIL_COUNT=$((FAIL_COUNT + 1)); printf '  %s[失败]%s %s\n' "$C_RED" "$C_RESET" "$1"; }
info() { printf '  %s[信息]%s %s\n' "$C_DIM" "$C_RESET" "$1"; }

open_browser_url() {
  local url="$1"
  local label="$2"
  if command -v open >/dev/null 2>&1; then
    open "$url" >/dev/null 2>&1 && printf '  %s-> 已在默认浏览器打开 %s: %s%s\n' "$C_GREEN" "$label" "$url" "$C_RESET" && return
  elif command -v wslview >/dev/null 2>&1; then
    wslview "$url" >/dev/null 2>&1 && printf '  %s-> 已在默认浏览器打开 %s: %s%s\n' "$C_GREEN" "$label" "$url" "$C_RESET" && return
  elif command -v xdg-open >/dev/null 2>&1; then
    xdg-open "$url" >/dev/null 2>&1 &
    printf '  %s-> 已在默认浏览器打开 %s: %s%s\n' "$C_GREEN" "$label" "$url" "$C_RESET"
    return
  elif command -v cmd.exe >/dev/null 2>&1; then
    local cmd_url="${url//&/^&}"
    cmd.exe /c start "" "$cmd_url" >/dev/null 2>&1 && printf '  %s-> 已在默认浏览器打开 %s: %s%s\n' "$C_GREEN" "$label" "$url" "$C_RESET" && return
  fi
  printf '  %s-> 未检测到图形浏览器打开命令，请手动复制访问: %s%s\n' "$C_YELLOW" "$url" "$C_RESET"
}

show_interactive_menu() {
  local is_interactive=false
  if [[ "$NO_PAUSE" != true && -t 0 && -t 1 ]]; then
    is_interactive=true
  fi

  printf '\n'
  if [[ "$REDACT" == true ]]; then
    if [[ "$is_interactive" == true ]]; then
      printf '%s当前处于脱敏模式（--redact），已自动隐藏外部扩展链接，界面已保持方便截图/录屏。%s\n' "$C_DIM" "$C_RESET"
      printf '%s按 Enter 键关闭退出... (自动化调用可加 --no-pause 跳过停留)%s' "$C_CYAN" "$C_RESET"
      read -r _ || true
    fi
    return
  fi

  printf '%s----------------------------------------------------------------------%s\n' "$C_DIM" "$C_RESET"
  printf '%s%s[一键快捷跳转]%s（环境调整稳定后，可直接输入序号用浏览器打开）\n' "$C_CYAN" "$C_BOLD" "$C_RESET"
  echo "  [1] Codex 单次接码·渠道2（首次过 add-phone 验证）  : goodshopit.online/products/codex-phone-once-channel-2"
  echo "  [2] Codex/OpenAI 30天独享保号（2条短信·防复验）    : goodshopit.online/products/goodshop-openai-pingme-30d"
  echo "  [3] ChatGPT Plus 本人直充（含 Codex 配额·免密码）  : goodshopit.online/products/goodshop-gpt-plus-direct"
  echo "  [4] Codex API 10M 短期包（跳过手机验证直连编码）   : goodshopit.online/products/goodshop-prodseller-codex10m"
  echo "  [5] Codex 点数加购 & 全部 GPT 现货分类页           : goodshopit.online/categories/gpt-recharge"
  echo "  [6] AI 福利站：Codex/GPT 充值与接码免费图文教程    : gptwelfare.com/guides/codex-recharge/"
  echo "  [7] GitHub 完整图文排查手册                        : ${REPO_URL}"
  if [[ "$is_interactive" == true ]]; then
    printf '%s  [Enter] 直接关闭退出%s\n' "$C_DIM" "$C_RESET"
  fi
  printf '%s----------------------------------------------------------------------%s\n' "$C_DIM" "$C_RESET"

  if [[ "$is_interactive" != true ]]; then
    return
  fi

  local choice=""
  while true; do
    printf '%s请输入 1~7 一键跳转浏览器，或直接按 Enter 退出: %s' "$C_CYAN" "$C_RESET"
    if ! read -r choice; then
      break
    fi
    choice="$(printf '%s' "$choice" | tr -d '[:space:]')"
    case "$choice" in
      ""|0|q|Q) break ;;
      1) open_browser_url "$SMS_ONCE_URL" "Codex 单次接码·渠道2" ;;
      2) open_browser_url "$SMS_30D_URL" "Codex/OpenAI 30天独享保号" ;;
      3) open_browser_url "$PLUS_DIRECT_URL" "ChatGPT Plus 本人直充" ;;
      4) open_browser_url "$CODEX_API_URL" "Codex API 10M 短期包" ;;
      5) open_browser_url "$SHOP_CAT_URL" "GoodShopit GPT/Codex 全部现货" ;;
      6) open_browser_url "$GUIDE_URL" "AI 福利站 Codex/GPT 图文教程" ;;
      7) open_browser_url "$REPO_URL" "GitHub 完整排查手册" ;;
      *) printf '  %s输入无效，请输入 1~7，或直接按 Enter 键关闭退出。%s\n' "$C_YELLOW" "$C_RESET" ;;
    esac
  done
}

mask_ip() {
  local ip="${1:-}"
  if [[ -z "$ip" || "$ip" == "unknown" ]]; then
    echo "未知"
    return
  fi
  if [[ "$REDACT" == true ]]; then
    if [[ "$ip" == *:* ]]; then
      echo "${ip%%:*}:****:****"
    elif [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
      echo "$ip" | awk -F. '{printf "%s.%s.*.*\n", $1, $2}'
    else
      echo "$ip"
    fi
  else
    echo "$ip"
  fi
}

sanitize_proxy_url() {
  local url="${1:-}"
  printf '%s' "$url" | sed -E 's#(://)[^/@]+@#\1***@#'
}

json_field() {
  local json="$1"
  local key="$2"
  printf '%s' "$json" \
    | grep -oE "\"${key}\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" 2>/dev/null \
    | head -n 1 \
    | sed -E "s/\"${key}\"[[:space:]]*:[[:space:]]*\"([^\"]*)\"/\1/" || true
}

parse_http_date_epoch() {
  local date_str="$1"
  local epoch=""

  if command -v python3 >/dev/null 2>&1; then
    epoch="$(python3 -c "import email.utils, sys; print(int(email.utils.parsedate_to_datetime(sys.argv[1]).timestamp()))" "$date_str" 2>/dev/null || true)"
  fi
  if [[ -z "$epoch" ]]; then
    epoch="$(date -u -d "$date_str" +%s 2>/dev/null || true)"
  fi
  if [[ -z "$epoch" ]]; then
    epoch="$(LC_ALL=C date -j -u -f '%a, %d %b %Y %H:%M:%S GMT' "$date_str" +%s 2>/dev/null || true)"
  fi
  printf '%s' "$epoch"
}

# ----------------------------- 前置检查 ---------------------------------------
if ! command -v curl >/dev/null 2>&1; then
  echo "错误：未检测到 curl 命令，请先安装 curl 后再运行本脚本。" >&2
  exit 1
fi

print_banner

# ==============================================================================
# [1/7] Codex CLI、auth.json 与 config.toml 配置检查
# ==============================================================================
section "1/7" "Codex CLI、auth.json 与 config.toml 配置检查"

if command -v codex >/dev/null 2>&1; then
  CODEX_VER="$(codex --version 2>/dev/null | head -n 1 || echo '未知版本')"
  ok "已检测到 codex 命令: $(command -v codex) (${CODEX_VER})"
else
  warn "未在 PATH 中检测到 codex CLI（若仅提前检测网络环境可忽略）"
  add_fix_hint "【安装 CLI】若尚未安装 Codex CLI，请在安装 Node.js 后执行：npm i -g @openai/codex。"
fi

if [[ -d "$HOME/.codex" ]]; then
  info "已检测到配置目录: ~/.codex"
  if [[ -f "$HOME/.codex/auth.json" ]]; then
    if [[ ! -s "$HOME/.codex/auth.json" ]]; then
      warn "~/.codex/auth.json 为空文件（易导致登录死循环或 missing chatgpt_account_id）"
      add_fix_hint "【清理损坏缓存】移除空 auth.json 后重登：mv ~/.codex/auth.json ~/.codex/auth.json.bak"
    elif command -v python3 >/dev/null 2>&1 && ! python3 -c "import json,sys; json.load(open(sys.argv[1],'r',encoding='utf-8'))" "$HOME/.codex/auth.json" 2>/dev/null; then
      fail "~/.codex/auth.json JSON 格式已损坏，将直接导致登录态无法写入"
      add_fix_hint "【修复损坏 auth.json】立即备份移除损坏文件：mv ~/.codex/auth.json ~/.codex/auth.json.bak，再重新执行 codex login。"
    elif ! grep -qE 'chatgpt_account_id|account_id|OPENAI_API_KEY' "$HOME/.codex/auth.json" 2>/dev/null; then
      warn "~/.codex/auth.json 缺少 account_id 字段，若出现 missing chatgpt_account_id 或反复回跳建议清理重登"
      add_fix_hint "【清理旧缓存】若登录死循环或报错，先备份移除旧凭证再重登：mv ~/.codex/auth.json ~/.codex/auth.json.bak"
    else
      warn "检测到历史 OAuth 缓存 (~/.codex/auth.json)，若登录反复跳转建议清理"
      add_fix_hint "【清理旧缓存】若登录死循环或报错，先备份移除旧凭证再重登：mv ~/.codex/auth.json ~/.codex/auth.json.bak"
    fi
  else
    ok "未发现残留的 ~/.codex/auth.json 缓存文件"
  fi
  if [[ -f "$HOME/.codex/config.toml" ]]; then
    if grep -qE '^[[:space:]]*(base_url|env_key|model_provider)[[:space:]]*=' "$HOME/.codex/config.toml" 2>/dev/null; then
      warn "~/.codex/config.toml 包含自定义 base_url / env_key / model_provider（使用 ChatGPT Plus 登录时请核对是否冲突）"
      add_fix_hint "【核对 config.toml】若改回官方 ChatGPT Plus 账号登录，请检查并注释 ~/.codex/config.toml 中自定义的第三方 model_provider / base_url 段。"
    else
      ok "已检测到 ~/.codex/config.toml，未发现明显的自定义 API 覆盖冲突"
    fi
  fi
else
  ok "本地状态干净：~/.codex 目录尚未初始化，无历史缓存干扰"
fi

# ==============================================================================
# [2/7] OAuth 本地回调端口 (localhost:1455) 占用检测
# ==============================================================================
section "2/7" "OAuth 本地回调端口 (localhost:1455) 占用检测"

PORT1455_INFO=""
if command -v lsof >/dev/null 2>&1; then
  PORT1455_INFO="$(lsof -nP -iTCP:1455 -sTCP:LISTEN 2>/dev/null | awk 'NR>1 {print $1"(PID="$2")"}' | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
elif command -v ss >/dev/null 2>&1; then
  PORT1455_INFO="$(ss -ltnp 'sport = :1455' 2>/dev/null | awk 'NR>1 {print $NF}' | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
elif command -v netstat >/dev/null 2>&1; then
  PORT1455_INFO="$(netstat -ano 2>/dev/null | grep -E '[:.]1455[[:space:]]+.*LISTEN' | head -n 2 | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
fi

if [[ -n "$PORT1455_INFO" ]]; then
  warn "检测到本地端口 1455 已被占用：${PORT1455_INFO}，可能导致 codex login 回调失败或卡死"
  add_fix_hint "【释放 1455 回调端口】先关闭占用 1455 端口的残留进程（例如 kill <PID>），再重新执行 codex login。"
else
  ok "本地回调端口 1455 空闲（OAuth 登录回调无端口冲突）"
fi

# ==============================================================================
# [3/7] 代理与环境变量检查
# ==============================================================================
section "3/7" "代理与环境变量检查"

PROXY_ACTIVE=false
for var in HTTP_PROXY HTTPS_PROXY ALL_PROXY http_proxy https_proxy all_proxy; do
  val="${!var:-}"
  if [[ -n "$val" ]]; then
    PROXY_ACTIVE=true
    info "终端环境变量 ${var}=$(sanitize_proxy_url "$val")"
  fi
done

if [[ "$PROXY_ACTIVE" == true ]]; then
  NO_PROXY_VAL="${NO_PROXY:-${no_proxy:-}}"
  if [[ "$NO_PROXY_VAL" == *"localhost"* && "$NO_PROXY_VAL" == *"127.0.0.1"* ]]; then
    ok "NO_PROXY 已放行本机回环地址（可避免 OAuth 登录回调卡死）"
  else
    warn "已设置终端代理，但 NO_PROXY 未放行 localhost / 127.0.0.1"
    info "修复命令: export NO_PROXY=\"localhost,127.0.0.1,::1\""
    add_fix_hint "【放行本地回调】执行：export NO_PROXY=\"localhost,127.0.0.1,::1\"，防止浏览器登录成功但终端回调报 Connection Refused。"
  fi
else
  info "未检测到终端代理环境变量（当前依赖系统 TUN 模式或直连路由）"
fi

if [[ -n "${OPENAI_API_KEY:-}" ]]; then
  KEY_LEN="${#OPENAI_API_KEY}"
  if (( KEY_LEN >= 10 )); then
    KEY_PREVIEW="${OPENAI_API_KEY:0:7}****..."
  else
    KEY_PREVIEW="****"
  fi
  ok "已配置 OPENAI_API_KEY (${KEY_PREVIEW}, 长度=${KEY_LEN})，可直接以 API Token 模式运行"
else
  info "未配置 OPENAI_API_KEY（当前将使用浏览器交互式 OAuth 登录模式）"
fi

if [[ -n "${OPENAI_BASE_URL:-}" ]]; then
  info "已配置自定义网关 OPENAI_BASE_URL=${OPENAI_BASE_URL}"
fi

# ==============================================================================
# [4/7] 出口 IPv4、归属地与 ASN 风控评估
# ==============================================================================
section "4/7" "出口 IPv4、归属地与 ASN 风控评估"

OUT_IP=""
OUT_COUNTRY=""
IPINFO_JSON="$(curl -4 -s --max-time 10 https://ipinfo.io/json 2>/dev/null || true)"

if [[ -z "$IPINFO_JSON" ]]; then
  fail "无法通过 IPv4 访问 ipinfo.io（请检查终端代理配置或开启 TUN 模式）"
  add_fix_hint "【修复网络连通性】当前终端无法正常出网，请先开启代理客户端的 TUN / 增强模式，或显式设置 HTTPS_PROXY 后重新自检。"
else
  OUT_IP="$(json_field "$IPINFO_JSON" "ip")"
  OUT_COUNTRY="$(json_field "$IPINFO_JSON" "country")"
  OUT_REGION="$(json_field "$IPINFO_JSON" "region")"
  OUT_ORG="$(json_field "$IPINFO_JSON" "org")"

  info "出口 IP  : $(mask_ip "$OUT_IP")"
  info "归属地区 : ${OUT_COUNTRY:-未知} (${OUT_REGION:-未知})"
  info "运营商   : ${OUT_ORG:-未知}"

  case "${OUT_COUNTRY:-}" in
    CN|HK|MO|RU|BY|IR|KP|SY|CU)
      fail "当前地区 '${OUT_COUNTRY}' 属于 OpenAI 受限区域，将直接触发 403 或拦截发码"
      add_fix_hint "【更换受支持地区】当前出口地区为 ${OUT_COUNTRY}（受限区），请切换至美国 (US)、日本 (JP)、新加坡 (SG) 或英国 (UK) 等受支持节点。"
      ;;
    "")
      warn "未能识别出口国家代码，请人工核对代理节点地区"
      ;;
    *)
      ok "出口地区 '${OUT_COUNTRY}' 属于 OpenAI 正常支持服务区"
      ;;
  esac

  if echo "${OUT_ORG:-}" | grep -iqE 'amazon|aws|google|digitalocean|vultr|linode|akamai|ovh|hetzner|oracle|alibaba|tencent|microsoft|azure|choopa|m247|datacamp'; then
    warn "检测到数据中心/云厂商机房 ASN (${OUT_ORG})，较易触发手机验证或收不到短信"
    add_fix_hint "【降低 IP 风控】当前为机房共享 IP 段，建议切换纯净住宅/原生 ISP 节点后再发送短信验证码，以减少静默丢码。"
  else
    ok "运营商 ASN 未命中常见高危共享机房特征，纯净度良好"
  fi
fi

# ==============================================================================
# [5/7] IPv6 双栈泄漏检测
# ==============================================================================
section "5/7" "IPv6 双栈泄漏检测"

IPV6_OUT="$(curl -6 -s --max-time 3 https://api64.ipify.org 2>/dev/null | tr -d '\r\n' || true)"

if [[ -n "$IPV6_OUT" && "$IPV6_OUT" == *:* ]]; then
  warn "检测到直连 IPv6 出口流量活跃: $(mask_ip "$IPV6_OUT")"
  info "IPv4 走代理而 IPv6 走直连会导致地区冲突，容易触发二次风控。"
  add_fix_hint "【关闭 IPv6 泄漏】在系统网络设置或代理客户端中禁用 IPv6 直连分流，避免双栈地区漂移。"
else
  ok "未检测到本机 IPv6 双栈泄漏（路由纯净）"
fi

# ==============================================================================
# [6/7] OpenAI 边缘网关与路由一致性检测
# ==============================================================================
section "6/7" "OpenAI 边缘网关与路由一致性检测"

CF_TRACE="$(curl -s --max-time 10 https://chatgpt.com/cdn-cgi/trace 2>/dev/null | tr -d '\r' || true)"
if [[ -n "$CF_TRACE" ]]; then
  CF_IP="$(printf '%s\n' "$CF_TRACE" | grep '^ip=' | head -n 1 | cut -d= -f2 || true)"
  CF_LOC="$(printf '%s\n' "$CF_TRACE" | grep '^loc=' | head -n 1 | cut -d= -f2 || true)"
  CF_COLO="$(printf '%s\n' "$CF_TRACE" | grep '^colo=' | head -n 1 | cut -d= -f2 || true)"
  CF_WARP="$(printf '%s\n' "$CF_TRACE" | grep '^warp=' | head -n 1 | cut -d= -f2 || true)"

  ok "Cloudflare 边缘节点连通正常（机房=${CF_COLO:-?}，识别地区=${CF_LOC:-?}，WARP=${CF_WARP:-off}）"
  info "OpenAI 侧看到的出口 IP: $(mask_ip "${CF_IP:-unknown}")"

  if [[ -n "$OUT_IP" && -n "$CF_IP" && "$OUT_IP" != "$CF_IP" ]]; then
    if [[ -n "$OUT_COUNTRY" && -n "$CF_LOC" && "$OUT_COUNTRY" != "$CF_LOC" ]]; then
      warn "检测到跨国路由分流！常规出口为 ${OUT_COUNTRY}，而访问 OpenAI 实际落点为 ${CF_LOC}（极易触发验证失败或掉线）"
    else
      warn "检测到代理路由分流！ipinfo 出口 IP 与 OpenAI 边缘识别 IP 不一致（或代理节点出口走了 IPv6）"
    fi
    add_fix_hint "【修复路由分流（强烈建议）】将代理切换为「全局模式」或固定规则，把 openai.com / chatgpt.com / auth.openai.com 统一锁定到同一纯净节点，并关闭代理出口 IPv6。"
  fi
else
  fail "无法连通 https://chatgpt.com/cdn-cgi/trace（TLS 被阻断或代理节点超时）"
  add_fix_hint "【修复 OpenAI 连通性】当前节点无法访问 chatgpt.com，请更换延迟更低、支持 OpenAI 解锁的节点后重试。"
fi

AUTH_CODE="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 https://auth.openai.com/ 2>/dev/null || true)"
AUTH_CODE="${AUTH_CODE:-000}"
if [[ "$AUTH_CODE" =~ ^(200|301|302|307|308|403|404)$ ]]; then
  if [[ "$AUTH_CODE" == "403" ]]; then
    warn "auth.openai.com 返回 HTTP 403（当前 IP 触发了 Cloudflare WAF 人机拦截）"
    add_fix_hint "【解除 403 拦截】auth.openai.com 对当前 IP 触发了 WAF 拦截，请更换更纯净的节点并等待 5~15 分钟后再登录。"
  else
    ok "登录鉴权网关 auth.openai.com 连通正常（HTTP ${AUTH_CODE}）"
  fi
else
  fail "无法访问登录网关 auth.openai.com（HTTP ${AUTH_CODE}）"
  add_fix_hint "【修复登录网关访问】auth.openai.com 不可达，请检查代理规则是否包含 openai.com 全域名。"
fi

# ==============================================================================
# [7/7] 系统时钟偏移检测（NTP / JWT）
# ==============================================================================
section "7/7" "系统时钟偏移检测（NTP / JWT 校验）"

SERVER_DATE="$(curl -sI --max-time 8 https://api.openai.com 2>/dev/null \
  | grep -i '^date:' | head -n 1 | sed -E 's/^[Dd]ate:[[:space:]]*//' | tr -d '\r' || true)"

if [[ -z "$SERVER_DATE" ]]; then
  warn "未能获取到远端 HTTP Date 时间头，请手动确认系统时间是否准确"
else
  LOCAL_EPOCH="$(date -u +%s)"
  REMOTE_EPOCH="$(parse_http_date_epoch "$SERVER_DATE")"

  if [[ -n "$REMOTE_EPOCH" && "$REMOTE_EPOCH" =~ ^[0-9]+$ ]]; then
    DIFF=$(( LOCAL_EPOCH - REMOTE_EPOCH ))
    ABS_DIFF=${DIFF#-}
    if (( ABS_DIFF <= 30 )); then
      ok "系统时钟与 OpenAI 服务端同步正常（误差: ${ABS_DIFF} 秒）"
    else
      fail "系统时钟偏差达 ${ABS_DIFF} 秒（超过 30 秒阈值），OAuth/JWT 令牌校验必败！"
      add_fix_hint "【校准系统时间】请开启系统自动时间同步（NTP），确保与标准 UTC 时差在 30 秒以内。"
    fi
  else
    info "远端 UTC 时间: ${SERVER_DATE}（请手动核对本机时间）"
  fi
fi

# ==============================================================================
# 诊断汇总、针对性优化方案与一键跳转
# ==============================================================================
printf '\n%s%s======================================================================%s\n' "$C_CYAN" "$C_BOLD" "$C_RESET"
printf '%s检测汇总：%s%s%d 通过%s | %s%d 警告%s | %s%d 失败%s\n' \
  "$C_BOLD" "$C_RESET" "$C_GREEN" "$PASS_COUNT" "$C_RESET" "$C_YELLOW" "$WARN_COUNT" "$C_RESET" "$C_RED" "$FAIL_COUNT" "$C_RESET"
printf '%s%s======================================================================%s\n' "$C_CYAN" "$C_BOLD" "$C_RESET"

EXIT_CODE=0
if (( FAIL_COUNT > 0 )); then
  printf '%s[综合结论]%s 存在阻断项，请先按下方步骤修复 [失败] 项后再尝试 '\''codex login'\'' 与发送短信验证码，\n' "$C_RED" "$C_RESET"
  echo "           否则极易触发 403、静默收不到短信或浪费验证次数。"
  EXIT_CODE=2
elif (( WARN_COUNT > 0 )); then
  printf '%s[综合结论]%s 基础网络已连通，但存在 [警告] 风险项。建议先按下方方案完成优化后再发验证码，\n' "$C_YELLOW" "$C_RESET"
  echo "           可显著提升【短信验证一次通过率】并保障【后续 Codex 长期稳定不掉线】。"
  EXIT_CODE=0
else
  printf '%s[综合结论]%s 环境已达到低风控稳定基线，可放心执行 '\''codex login'\'' 完成短信验证并稳定使用 Codex！\n' "$C_GREEN" "$C_RESET"
  EXIT_CODE=0
fi

if (( ${#FIX_HINTS[@]} > 0 )); then
  printf '\n%s%s[针对性优化方案]%s（按顺序处理即可快速达标）\n' "$C_YELLOW" "$C_BOLD" "$C_RESET"
  IDX=1
  for hint in "${FIX_HINTS[@]}"; do
    printf '  %d. %s\n' "$IDX" "$hint"
    IDX=$((IDX + 1))
  done
fi

if [[ "$REDACT" == true ]]; then
  printf '%s排查手册：%s%s\n' "$C_DIM" "$REPO_URL" "$C_RESET"
fi

show_interactive_menu
exit "$EXIT_CODE"
