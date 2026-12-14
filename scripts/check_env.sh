#!/usr/bin/env bash
# ==============================================================================
# Codex CLI Login & Network Environment Pre-Flight Diagnostic Tool
# Platform : macOS / Linux / WSL2
# Purpose  : Verify a clean, stable network & runtime environment before
#            'codex login' so SMS verification succeeds on the first try and
#            subsequent Codex CLI usage stays stable.
# Usage    : ./scripts/check_env.sh [--redact] [--no-pause]
#            --redact,   -r : Mask outbound IP octets (safe for screenshots/videos)
#            --no-pause, -n : Exit immediately without waiting for Enter key
# ==============================================================================

set -uo pipefail

# ----------------------------- Configuration ----------------------------------
REDACT=false
NO_PAUSE=false
for arg in "$@"; do
  case "$arg" in
    --redact|-r) REDACT=true ;;
    --no-pause|-n) NO_PAUSE=true ;;
    --help|-h)
      echo "Usage: $0 [--redact] [--no-pause]"
      echo "  --redact,   -r   Mask outbound IP address for safe sharing/recording"
      echo "  --no-pause, -n   Do not pause at the end (useful for scripts/CI)"
      echo ""
      echo "Purpose:"
      echo "  Pre-flight check before codex login & SMS verification to reduce"
      echo "  risk-control failures, silent SMS drops, and session instability."
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      echo "Usage: $0 [--redact] [--no-pause]" >&2
      exit 1
      ;;
  esac
done

PASS_COUNT=0
WARN_COUNT=0
FAIL_COUNT=0

# ----------------------------- Terminal Colors --------------------------------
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

# ----------------------------- Helper Functions -------------------------------
print_banner() {
  printf '%s%s' "$C_CYAN" "$C_BOLD"
  echo "======================================================================"
  echo "   Codex CLI Auth & Network Pre-Flight Diagnostics (v1.0.1)"
  echo "======================================================================"
  printf '%s' "$C_RESET"
  printf '%sOS: %s | Host Time (UTC): %s | Redact Mode: %s%s\n\n' \
    "$C_DIM" "$(uname -s) $(uname -m)" "$(date -u '+%Y-%m-%d %H:%M:%S')" "$REDACT" "$C_RESET"
  printf '%s%s[自检说明 / Why Pre-Flight Check]%s\n' "$C_CYAN" "$C_BOLD" "$C_RESET"
  echo "  目的：在执行 codex login 及手机短信验证前，先确认网络与本地环境稳定，"
  echo "        避免因 IP 风控、代理分流、IPv6 泄漏或时钟偏差导致收不到码或反复验证，"
  echo "        确保【短信验证一次成功】并保障【后续长期稳定使用 Codex CLI】。"
  printf '%s  判读：[PASS] 符合低风控基线 | [WARN] 可用但易触发风控/丢码 | [FAIL] 需先修复再登录%s\n' "$C_DIM" "$C_RESET"
}

wait_before_exit() {
  if [[ "$NO_PAUSE" == true ]]; then
    return
  fi
  if [[ -t 0 && -t 1 ]]; then
    printf '\n%s自检已完成，当前结果界面已保持（方便截图或对照排查）。%s\n' "$C_DIM" "$C_RESET"
    printf '%s按 Enter 键关闭退出... (脚本自动化调用可加 --no-pause 跳过停留)%s' "$C_CYAN" "$C_RESET"
    read -r _ || true
  fi
}

section() {
  printf '\n%s%s[%s] %s%s\n' "$C_CYAN" "$C_BOLD" "$1" "$2" "$C_RESET"
  printf '%s----------------------------------------------------------------------%s\n' "$C_DIM" "$C_RESET"
}

ok()   { PASS_COUNT=$((PASS_COUNT + 1)); printf '  %s[PASS]%s %s\n' "$C_GREEN" "$C_RESET" "$1"; }
warn() { WARN_COUNT=$((WARN_COUNT + 1)); printf '  %s[WARN]%s %s\n' "$C_YELLOW" "$C_RESET" "$1"; }
fail() { FAIL_COUNT=$((FAIL_COUNT + 1)); printf '  %s[FAIL]%s %s\n' "$C_RED" "$C_RESET" "$1"; }
info() { printf '  %s[INFO]%s %s\n' "$C_DIM" "$C_RESET" "$1"; }

mask_ip() {
  local ip="${1:-}"
  if [[ -z "$ip" || "$ip" == "unknown" ]]; then
    echo "unknown"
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

# Strip embedded credentials from proxy URLs (e.g., http://user:pass@host:port)
sanitize_proxy_url() {
  local url="${1:-}"
  printf '%s' "$url" | sed -E 's#(://)[^/@]+@#\1***@#'
}

# Lightweight JSON string extractor (avoids jq dependency)
json_field() {
  local json="$1"
  local key="$2"
  printf '%s' "$json" \
    | grep -oE "\"${key}\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" 2>/dev/null \
    | head -n 1 \
    | sed -E "s/\"${key}\"[[:space:]]*:[[:space:]]*\"([^\"]*)\"/\1/" || true
}

# Parse HTTP Date header into Unix epoch (python3 -> GNU date -> BSD date)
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

# ----------------------------- Preflight Check --------------------------------
if ! command -v curl >/dev/null 2>&1; then
  echo "Error: 'curl' is required to run this diagnostic script." >&2
  exit 1
fi

print_banner

# ==============================================================================
# [1/6] CLI & Runtime Check
# ==============================================================================
section "1/6" "Codex CLI & Local Config"

if command -v codex >/dev/null 2>&1; then
  CODEX_VER="$(codex --version 2>/dev/null | head -n 1 || echo 'unknown')"
  ok "codex binary found: $(command -v codex) (${CODEX_VER})"
else
  warn "codex CLI not found in PATH (skip if testing network only)"
fi

if [[ -d "$HOME/.codex" ]]; then
  info "Config directory exists: ~/.codex"
  if [[ -f "$HOME/.codex/auth.json" ]]; then
    warn "Cached OAuth token found (~/.codex/auth.json). If login loops, back it up and remove it."
  else
    ok "No stale ~/.codex/auth.json cache detected"
  fi
  if [[ -f "$HOME/.codex/config.toml" ]]; then
    info "Custom config detected: ~/.codex/config.toml"
  fi
else
  ok "Clean state: ~/.codex directory not initialized yet"
fi

# ==============================================================================
# [2/6] Proxy & Auth Environment Variables
# ==============================================================================
section "2/6" "Proxy & Environment Variables"

PROXY_ACTIVE=false
for var in HTTP_PROXY HTTPS_PROXY ALL_PROXY http_proxy https_proxy all_proxy; do
  val="${!var:-}"
  if [[ -n "$val" ]]; then
    PROXY_ACTIVE=true
    info "${var}=$(sanitize_proxy_url "$val")"
  fi
done

if [[ "$PROXY_ACTIVE" == true ]]; then
  NO_PROXY_VAL="${NO_PROXY:-${no_proxy:-}}"
  if [[ "$NO_PROXY_VAL" == *"localhost"* && "$NO_PROXY_VAL" == *"127.0.0.1"* ]]; then
    ok "Loopback bypass configured in NO_PROXY (prevents OAuth callback failure)"
  else
    warn "Proxy env is set, but NO_PROXY does not explicitly include localhost/127.0.0.1"
    info "Fix: export NO_PROXY=\"localhost,127.0.0.1,::1\""
  fi
else
  info "No shell proxy env vars set (relying on system TUN / direct routing)"
fi

if [[ -n "${OPENAI_API_KEY:-}" ]]; then
  KEY_LEN="${#OPENAI_API_KEY}"
  if (( KEY_LEN >= 10 )); then
    KEY_PREVIEW="${OPENAI_API_KEY:0:7}****..."
  else
    KEY_PREVIEW="****"
  fi
  ok "OPENAI_API_KEY is set (${KEY_PREVIEW}, length=${KEY_LEN}) — API Token mode ready"
else
  info "OPENAI_API_KEY is not set (using interactive OAuth login mode)"
fi

if [[ -n "${OPENAI_BASE_URL:-}" ]]; then
  info "OPENAI_BASE_URL=${OPENAI_BASE_URL}"
fi

# ==============================================================================
# [3/6] Outbound IPv4, Region & ASN Risk Assessment
# ==============================================================================
section "3/6" "Outbound IPv4 & ASN Risk Profile"

OUT_IP=""
IPINFO_JSON="$(curl -4 -s --max-time 8 https://ipinfo.io/json 2>/dev/null || true)"

if [[ -z "$IPINFO_JSON" ]]; then
  fail "Unable to reach ipinfo.io over IPv4 (check terminal proxy/TUN routing)"
else
  OUT_IP="$(json_field "$IPINFO_JSON" "ip")"
  OUT_COUNTRY="$(json_field "$IPINFO_JSON" "country")"
  OUT_REGION="$(json_field "$IPINFO_JSON" "region")"
  OUT_ORG="$(json_field "$IPINFO_JSON" "org")"

  info "Exit IP  : $(mask_ip "$OUT_IP")"
  info "Location : ${OUT_COUNTRY:-unknown} (${OUT_REGION:-unknown})"
  info "ASN/Org  : ${OUT_ORG:-unknown}"

  # Restricted region check
  case "${OUT_COUNTRY:-}" in
    CN|HK|MO|RU|BY|IR|KP|SY|CU)
      fail "Region '${OUT_COUNTRY}' is restricted by OpenAI — will trigger 403 or forced verification"
      ;;
    "")
      warn "Could not determine country code from ipinfo.io"
      ;;
    *)
      ok "Region '${OUT_COUNTRY}' is outside major blocked zones"
      ;;
  esac

  # High-density datacenter ASN heuristic check
  if echo "${OUT_ORG:-}" | grep -iqE 'amazon|aws|google|digitalocean|vultr|linode|akamai|ovh|hetzner|oracle|alibaba|tencent|microsoft|azure|choopa|m247|datacamp'; then
    warn "Datacenter/Cloud ASN detected (${OUT_ORG}). High risk of triggering Step-up Phone Verification."
  else
    ok "ISP/ASN does not match common high-risk datacenter patterns"
  fi
fi

# ==============================================================================
# [4/6] Dual-Stack IPv6 Leak Check
# ==============================================================================
section "4/6" "IPv6 Leak Detection"

IPV6_OUT="$(curl -6 -s --max-time 3 https://api64.ipify.org 2>/dev/null | tr -d '\r\n' || true)"

if [[ -n "$IPV6_OUT" && "$IPV6_OUT" == *:* ]]; then
  warn "IPv6 outbound traffic is active: $(mask_ip "$IPV6_OUT")"
  info "Dual-stack leaks can cause region mismatch between IPv4 proxy and direct IPv6."
else
  ok "No IPv6 leak detected (IPv6 disabled or blocked on terminal route)"
fi

# ==============================================================================
# [5/6] OpenAI Edge Gateway (Cloudflare Trace) & Reachability
# ==============================================================================
section "5/6" "OpenAI Edge Gateway & TLS Reachability"

CF_TRACE="$(curl -s --max-time 8 https://chatgpt.com/cdn-cgi/trace 2>/dev/null | tr -d '\r' || true)"
if [[ -n "$CF_TRACE" ]]; then
  CF_IP="$(printf '%s\n' "$CF_TRACE" | grep '^ip=' | head -n 1 | cut -d= -f2 || true)"
  CF_LOC="$(printf '%s\n' "$CF_TRACE" | grep '^loc=' | head -n 1 | cut -d= -f2 || true)"
  CF_COLO="$(printf '%s\n' "$CF_TRACE" | grep '^colo=' | head -n 1 | cut -d= -f2 || true)"
  CF_WARP="$(printf '%s\n' "$CF_TRACE" | grep '^warp=' | head -n 1 | cut -d= -f2 || true)"

  ok "Cloudflare edge reachable (Colo=${CF_COLO:-?}, Loc=${CF_LOC:-?}, WARP=${CF_WARP:-off})"
  info "Edge-seen IP: $(mask_ip "${CF_IP:-unknown}")"

  if [[ -n "$OUT_IP" && -n "$CF_IP" && "$OUT_IP" != "$CF_IP" ]]; then
    warn "Route split detected! ipinfo IP != OpenAI Edge IP (check proxy split-tunnel rules)"
  fi
else
  fail "Failed to reach https://chatgpt.com/cdn-cgi/trace (TLS/network blocked)"
fi

AUTH_CODE="$(curl -s -o /dev/null -w '%{http_code}' --max-time 8 https://auth.openai.com/ 2>/dev/null || true)"
AUTH_CODE="${AUTH_CODE:-000}"
if [[ "$AUTH_CODE" =~ ^(200|301|302|307|308|403|404)$ ]]; then
  if [[ "$AUTH_CODE" == "403" ]]; then
    warn "auth.openai.com returned HTTP 403 (WAF/Cloudflare challenge active on this IP)"
  else
    ok "auth.openai.com reachable (HTTP ${AUTH_CODE})"
  fi
else
  fail "auth.openai.com unreachable (HTTP ${AUTH_CODE})"
fi

# ==============================================================================
# [6/6] System Clock Skew Check (OAuth / JWT Integrity)
# ==============================================================================
section "6/6" "System Clock Skew (NTP / JWT Check)"

SERVER_DATE="$(curl -sI --max-time 5 https://api.openai.com 2>/dev/null \
  | grep -i '^date:' | head -n 1 | sed -E 's/^[Dd]ate:[[:space:]]*//' | tr -d '\r' || true)"

if [[ -z "$SERVER_DATE" ]]; then
  warn "Could not fetch remote HTTP Date header to verify clock skew"
else
  LOCAL_EPOCH="$(date -u +%s)"
  REMOTE_EPOCH="$(parse_http_date_epoch "$SERVER_DATE")"

  if [[ -n "$REMOTE_EPOCH" && "$REMOTE_EPOCH" =~ ^[0-9]+$ ]]; then
    DIFF=$(( LOCAL_EPOCH - REMOTE_EPOCH ))
    ABS_DIFF=${DIFF#-}
    if (( ABS_DIFF <= 30 )); then
      ok "Clock synced with OpenAI edge (skew: ${ABS_DIFF}s)"
    else
      fail "Clock skew is ${ABS_DIFF}s (>30s). OAuth state / JWT verification will fail!"
    fi
  else
    info "Remote UTC: ${SERVER_DATE} (auto-diff unavailable; verify manually)"
  fi
fi

# ==============================================================================
# Diagnostic Summary & Next Steps
# ==============================================================================
printf '\n%s%s======================================================================%s\n' "$C_CYAN" "$C_BOLD" "$C_RESET"
printf '%sSummary:%s %s%d PASS%s | %s%d WARN%s | %s%d FAIL%s\n' \
  "$C_BOLD" "$C_RESET" "$C_GREEN" "$PASS_COUNT" "$C_RESET" "$C_YELLOW" "$WARN_COUNT" "$C_RESET" "$C_RED" "$FAIL_COUNT" "$C_RESET"
printf '%s%s======================================================================%s\n' "$C_CYAN" "$C_BOLD" "$C_RESET"

EXIT_CODE=0
if (( FAIL_COUNT > 0 )); then
  printf '%s[行动建议]%s 存在阻断项，请先修复上方 [FAIL] 项再执行 '\''codex login'\'' 或发送短信验证码，\n' "$C_RED" "$C_RESET"
  echo "           否则极易触发 403、静默收不到短信或浪费验证次数。"
  EXIT_CODE=2
elif (( WARN_COUNT > 0 )); then
  printf '%s[行动建议]%s 当前网络已连通，但存在 [WARN] 风险项（如机房 IP、路由分流或残留 auth.json）。\n' "$C_YELLOW" "$C_RESET"
  echo "           建议先按提示优化，以提高短信验证一次通过率并减少后续掉线。"
  EXIT_CODE=0
else
  printf '%s[行动建议]%s 环境已达到低风控稳定基线，可放心执行 '\''codex login'\'' 完成短信验证并稳定使用 Codex。\n' "$C_GREEN" "$C_RESET"
  EXIT_CODE=0
fi
printf '%s排查手册：https://github.com/betterzhu6-glitch/codex-login-troubleshooter%s\n' "$C_DIM" "$C_RESET"

wait_before_exit
exit "$EXIT_CODE"
