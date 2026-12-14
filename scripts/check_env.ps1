# ==============================================================================
# Codex CLI Login & Network Environment Pre-Flight Diagnostic Tool
# Platform : Windows PowerShell 5.1 / PowerShell 7+
# Purpose  : Verify a clean, stable network & runtime environment before
#            'codex login' so SMS verification succeeds on the first try and
#            subsequent Codex CLI usage stays stable.
# Usage    : .\scripts\check_env.ps1 [-Redact] [-NoPause] [-Help]
#            -Redact,  -r : Mask outbound IP octets (safe for screenshots/videos)
#            -NoPause, -n : Exit immediately without waiting for Enter key
# ==============================================================================

[CmdletBinding()]
param(
    [Alias('r')]
    [switch]$Redact,

    [Alias('n')]
    [switch]$NoPause,

    [Alias('h')]
    [switch]$Help
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'SilentlyContinue'

if ($Help) {
    Write-Host 'Usage: .\scripts\check_env.ps1 [-Redact] [-NoPause]'
    Write-Host '  -Redact,  -r   Mask outbound IP address for safe sharing/recording'
    Write-Host '  -NoPause, -n   Do not pause at the end (useful for scripts/CI)'
    Write-Host ''
    Write-Host 'Purpose:'
    Write-Host '  Pre-flight check before codex login & SMS verification to reduce'
    Write-Host '  risk-control failures, silent SMS drops, and session instability.'
    exit 0
}

# Ensure TLS 1.2+ on Windows PowerShell 5.1
try {
    $proto = [Net.SecurityProtocolType]::Tls12
    if ([Enum]::GetNames([Net.SecurityProtocolType]) -contains 'Tls13') {
        $proto = $proto -bor [Net.SecurityProtocolType]::Tls13
    }
    [Net.ServicePointManager]::SecurityProtocol = $proto
} catch {
    # Fallback to system default
}

$script:PassCount = 0
$script:WarnCount = 0
$script:FailCount = 0
$script:NoColor = -not [string]::IsNullOrEmpty($env:NO_COLOR)

# ----------------------------- Helper Functions -------------------------------
function Write-ColorLine {
    param(
        [string]$Text,
        [ConsoleColor]$Color = [ConsoleColor]::Gray,
        [switch]$NoNewline
    )
    if ($script:NoColor) {
        if ($NoNewline) { Write-Host -NoNewline $Text } else { Write-Host $Text }
    } else {
        if ($NoNewline) { Write-Host -NoNewline $Text -ForegroundColor $Color } else { Write-Host $Text -ForegroundColor $Color }
    }
}

function Write-Banner {
    $utcNow = [DateTime]::UtcNow.ToString('yyyy-MM-dd HH:mm:ss')
    $osVer = [System.Environment]::OSVersion.VersionString
    $psVer = $PSVersionTable.PSVersion.ToString()
    Write-ColorLine '======================================================================' -Color Cyan
    Write-ColorLine '   Codex CLI Auth & Network Pre-Flight Diagnostics (v1.0.1)' -Color Cyan
    Write-ColorLine '======================================================================' -Color Cyan
    Write-ColorLine ("OS: {0} | PS: {1} | UTC: {2} | Redact: {3}" -f $osVer, $psVer, $utcNow, ([bool]$Redact)) -Color DarkGray
    Write-Host ''
    Write-ColorLine '[自检说明 / Why Pre-Flight Check]' -Color Cyan
    Write-Host '  目的：在执行 codex login 及手机短信验证前，先确认网络与本地环境稳定，'
    Write-Host '        避免因 IP 风控、代理分流、IPv6 泄漏或时钟偏差导致收不到码或反复验证，'
    Write-Host '        确保【短信验证一次成功】并保障【后续长期稳定使用 Codex CLI】。'
    Write-ColorLine '  判读：[PASS] 符合低风控基线 | [WARN] 可用但易触发风控/丢码 | [FAIL] 需先修复再登录' -Color DarkGray
}

function Write-Section {
    param([string]$Index, [string]$Title)
    Write-Host ''
    Write-ColorLine ("[{0}] {1}" -f $Index, $Title) -Color Cyan
    Write-ColorLine '----------------------------------------------------------------------' -Color DarkGray
}

function Write-Ok {
    param([string]$Message)
    $script:PassCount++
    Write-Host -NoNewline '  '
    Write-ColorLine '[PASS]' -Color Green -NoNewline
    Write-Host (" {0}" -f $Message)
}

function Write-Warn {
    param([string]$Message)
    $script:WarnCount++
    Write-Host -NoNewline '  '
    Write-ColorLine '[WARN]' -Color Yellow -NoNewline
    Write-Host (" {0}" -f $Message)
}

function Write-Fail {
    param([string]$Message)
    $script:FailCount++
    Write-Host -NoNewline '  '
    Write-ColorLine '[FAIL]' -Color Red -NoNewline
    Write-Host (" {0}" -f $Message)
}

function Write-Info {
    param([string]$Message)
    Write-Host -NoNewline '  '
    Write-ColorLine '[INFO]' -Color DarkGray -NoNewline
    Write-Host (" {0}" -f $Message)
}

function Wait-BeforeExit {
    if ($NoPause) { return }
    if (-not [Environment]::UserInteractive) { return }
    try {
        if ([Console]::IsInputRedirected) { return }
    } catch {
        # Some hosts (e.g. PowerShell ISE) may throw on Console.IsInputRedirected
    }
    Write-Host ''
    Write-ColorLine '自检已完成，当前结果界面已保持（方便截图或对照排查）。' -Color DarkGray
    Write-ColorLine '按 Enter 键关闭窗口... (脚本自动化调用可加 -NoPause 跳过停留)' -Color Cyan
    try {
        $null = Read-Host
    } catch {
        # Ignore host read errors
    }
}

function Mask-IpAddress {
    param([string]$Ip)
    if ([string]::IsNullOrWhiteSpace($Ip) -or $Ip -eq 'unknown') {
        return 'unknown'
    }
    if (-not $Redact) {
        return $Ip
    }
    if ($Ip -like '*:*') {
        $first = ($Ip -split ':')[0]
        return ("{0}:****:****" -f $first)
    }
    if ($Ip -match '^(\d{1,3})\.(\d{1,3})\.\d{1,3}\.\d{1,3}$') {
        return ("{0}.{1}.*.*" -f $Matches[1], $Matches[2])
    }
    return $Ip
}

function Sanitize-ProxyUrl {
    param([string]$Url)
    if ([string]::IsNullOrWhiteSpace($Url)) { return '' }
    return ($Url -replace '(://)[^/@]+@', '$1***@')
}

function Get-EffectiveProxy {
    foreach ($name in @('HTTPS_PROXY', 'https_proxy', 'HTTP_PROXY', 'http_proxy', 'ALL_PROXY', 'all_proxy')) {
        $v = [Environment]::GetEnvironmentVariable($name)
        if (-not [string]::IsNullOrWhiteSpace($v)) {
            return $v.Trim()
        }
    }
    try {
        $inet = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
        if ($inet.ProxyEnable -eq 1 -and -not [string]::IsNullOrWhiteSpace($inet.ProxyServer)) {
            $srv = $inet.ProxyServer.Trim()
            # Handle per-protocol syntax like "http=127.0.0.1:7890;https=127.0.0.1:7890"
            if ($srv -match 'https=([^;]+)') {
                $srv = $Matches[1]
            } elseif ($srv -match 'http=([^;]+)') {
                $srv = $Matches[1]
            }
            if ($srv -notmatch '^[a-zA-Z]+://') {
                $srv = "http://$srv"
            }
            return $srv
        }
    } catch {
        # Ignore registry read errors
    }
    return $null
}

function Invoke-HttpProbe {
    param(
        [Parameter(Mandatory = $true)][string]$Uri,
        [string]$Method = 'GET',
        [int]$TimeoutSec = 10,
        [string]$ProxyUri = $null
    )

    $result = [PSCustomObject]@{
        Success    = $false
        StatusCode = 0
        Content    = ''
        DateHeader = ''
        Error      = ''
    }

    try {
        $req = [System.Net.HttpWebRequest]::Create($Uri)
        $req.Method = $Method
        $req.Timeout = $TimeoutSec * 1000
        $req.ReadWriteTimeout = $TimeoutSec * 1000
        $req.AllowAutoRedirect = $false
        $req.UserAgent = 'codex-login-troubleshooter/1.0.1'

        if (-not [string]::IsNullOrWhiteSpace($ProxyUri)) {
            $parsedProxy = [Uri]$ProxyUri
            $webProxy = New-Object System.Net.WebProxy($parsedProxy.GetLeftPart([System.UriPartial]::Authority))
            if (-not [string]::IsNullOrEmpty($parsedProxy.UserInfo)) {
                $credParts = $parsedProxy.UserInfo -split ':', 2
                $proxyUser = [Uri]::UnescapeDataString($credParts[0])
                $proxyPass = if ($credParts.Count -gt 1) { [Uri]::UnescapeDataString($credParts[1]) } else { '' }
                $webProxy.Credentials = New-Object System.Net.NetworkCredential($proxyUser, $proxyPass)
            }
            $req.Proxy = $webProxy
        }

        $resp = $req.GetResponse()
        try {
            $result.Success = $true
            $result.StatusCode = [int]$resp.StatusCode
            if ($resp.Headers['Date']) {
                $result.DateHeader = $resp.Headers['Date']
            }
            if ($Method -ne 'HEAD') {
                $stream = $resp.GetResponseStream()
                if ($stream) {
                    $reader = New-Object System.IO.StreamReader($stream)
                    $result.Content = $reader.ReadToEnd()
                    $reader.Close()
                }
            }
        } finally {
            $resp.Close()
        }
    } catch [System.Net.WebException] {
        $result.Error = $_.Exception.Message
        $errResp = $_.Exception.Response
        if ($errResp) {
            try {
                $result.StatusCode = [int]$errResp.StatusCode
                if ($errResp.Headers['Date']) {
                    $result.DateHeader = $errResp.Headers['Date']
                }
                $errResp.Close()
            } catch {
                # Ignore response close issues
            }
        }
    } catch {
        $result.Error = $_.Exception.Message
    }

    return $result
}

$script:EffectiveProxy = Get-EffectiveProxy
$script:CurlPath = $null
$curlCmd = Get-Command 'curl.exe' -ErrorAction SilentlyContinue
if ($curlCmd) { $script:CurlPath = $curlCmd.Source }

Write-Banner

# ==============================================================================
# [1/6] CLI & Runtime Check
# ==============================================================================
Write-Section '1/6' 'Codex CLI & Local Config'

$codexCmd = Get-Command 'codex' -ErrorAction SilentlyContinue
if ($codexCmd) {
    $codexVer = (& $codexCmd.Source --version 2>$null | Select-Object -First 1)
    if ([string]::IsNullOrWhiteSpace($codexVer)) { $codexVer = 'unknown' }
    Write-Ok ("codex binary found: {0} ({1})" -f $codexCmd.Source, $codexVer)
} else {
    Write-Warn 'codex CLI not found in PATH (skip if testing network only)'
}

$codexDir = Join-Path $HOME '.codex'
if (Test-Path $codexDir) {
    Write-Info ("Config directory exists: {0}" -f $codexDir)
    $authFile = Join-Path $codexDir 'auth.json'
    if (Test-Path $authFile) {
        Write-Warn 'Cached OAuth token found (~/.codex/auth.json). If login loops, back it up and remove it.'
    } else {
        Write-Ok 'No stale ~/.codex/auth.json cache detected'
    }
    $cfgFile = Join-Path $codexDir 'config.toml'
    if (Test-Path $cfgFile) {
        Write-Info 'Custom config detected: ~/.codex/config.toml'
    }
} else {
    Write-Ok 'Clean state: ~/.codex directory not initialized yet'
}

# ==============================================================================
# [2/6] Proxy & Auth Environment Variables
# ==============================================================================
Write-Section '2/6' 'Proxy & Environment Variables'

$shellProxyActive = $false
foreach ($varName in @('HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY')) {
    $val = [Environment]::GetEnvironmentVariable($varName)
    if (-not [string]::IsNullOrWhiteSpace($val)) {
        $shellProxyActive = $true
        Write-Info ("{0}={1}" -f $varName, (Sanitize-ProxyUrl $val))
    }
}

$winProxyEnabled = $false
try {
    $inetSettings = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
    if ($inetSettings.ProxyEnable -eq 1 -and -not [string]::IsNullOrWhiteSpace($inetSettings.ProxyServer)) {
        $winProxyEnabled = $true
        Write-Info ("Windows System Proxy (WinINET): {0}" -f (Sanitize-ProxyUrl $inetSettings.ProxyServer))
    } elseif (-not [string]::IsNullOrWhiteSpace($inetSettings.AutoConfigURL)) {
        Write-Info ("Windows PAC AutoConfigURL: {0}" -f $inetSettings.AutoConfigURL)
    }
} catch {
    # Ignore
}

if ($shellProxyActive) {
    $noProxyVal = [Environment]::GetEnvironmentVariable('NO_PROXY')
    if ([string]::IsNullOrWhiteSpace($noProxyVal)) {
        $noProxyVal = [Environment]::GetEnvironmentVariable('no_proxy')
    }
    if ($noProxyVal -and ($noProxyVal -like '*localhost*') -and ($noProxyVal -like '*127.0.0.1*')) {
        Write-Ok 'Loopback bypass configured in NO_PROXY (prevents OAuth callback failure)'
    } else {
        Write-Warn 'Shell proxy env is set, but NO_PROXY does not explicitly include localhost/127.0.0.1'
        Write-Info 'Fix: $env:NO_PROXY = "localhost,127.0.0.1,::1"'
    }
} elseif ($winProxyEnabled) {
    Write-Warn 'Windows System Proxy is ON, but shell HTTP_PROXY/HTTPS_PROXY is unset (CLI traffic may bypass browser proxy unless TUN mode is enabled)'
    Write-Info ('Optional Fix: $env:HTTPS_PROXY = "{0}"; $env:NO_PROXY = "localhost,127.0.0.1,::1"' -f (Sanitize-ProxyUrl $script:EffectiveProxy))
} else {
    Write-Info 'No shell or WinINET proxy set (relying on system TUN / direct routing)'
}

$apiKey = [Environment]::GetEnvironmentVariable('OPENAI_API_KEY')
if (-not [string]::IsNullOrWhiteSpace($apiKey)) {
    $keyLen = $apiKey.Length
    if ($keyLen -ge 10) {
        $keyPreview = ("{0}****..." -f $apiKey.Substring(0, 7))
    } else {
        $keyPreview = '****'
    }
    Write-Ok ("OPENAI_API_KEY is set ({0}, length={1}) -- API Token mode ready" -f $keyPreview, $keyLen)
} else {
    Write-Info 'OPENAI_API_KEY is not set (using interactive OAuth login mode)'
}

$baseUrl = [Environment]::GetEnvironmentVariable('OPENAI_BASE_URL')
if (-not [string]::IsNullOrWhiteSpace($baseUrl)) {
    Write-Info ("OPENAI_BASE_URL={0}" -f $baseUrl)
}

# ==============================================================================
# [3/6] Outbound IPv4, Region & ASN Risk Assessment
# ==============================================================================
Write-Section '3/6' 'Outbound IPv4 & ASN Risk Profile'

$outIp = ''
$ipInfoRaw = ''

if ($script:CurlPath) {
    $curlArgs = @('-4', '-s', '--max-time', '10')
    if ($script:EffectiveProxy) {
        $curlArgs += @('--proxy', $script:EffectiveProxy)
    }
    $curlArgs += 'https://ipinfo.io/json'
    $ipInfoRaw = (& $script:CurlPath @curlArgs 2>$null) -join "`n"
}

if ([string]::IsNullOrWhiteSpace($ipInfoRaw)) {
    $probeIp = Invoke-HttpProbe -Uri 'https://ipinfo.io/json' -TimeoutSec 10 -ProxyUri $script:EffectiveProxy
    if ($probeIp.Success) {
        $ipInfoRaw = $probeIp.Content
    }
}

if ([string]::IsNullOrWhiteSpace($ipInfoRaw)) {
    Write-Fail 'Unable to reach ipinfo.io over IPv4 (check terminal proxy/TUN routing)'
} else {
    $ipData = $null
    try {
        $ipData = $ipInfoRaw | ConvertFrom-Json
    } catch {
        $ipData = $null
    }

    if (-not $ipData) {
        Write-Warn 'Received non-JSON response from ipinfo.io (possibly rate-limited or intercepted)'
    } else {
        $outIp = if ($ipData.PSObject.Properties['ip']) { [string]$ipData.ip } else { '' }
        $outCountry = if ($ipData.PSObject.Properties['country']) { [string]$ipData.country } else { '' }
        $outRegion = if ($ipData.PSObject.Properties['region']) { [string]$ipData.region } else { '' }
        $outOrg = if ($ipData.PSObject.Properties['org']) { [string]$ipData.org } else { '' }

        Write-Info ("Exit IP  : {0}" -f (Mask-IpAddress $outIp))
        Write-Info ("Location : {0} ({1})" -f ($(if ($outCountry) { $outCountry } else { 'unknown' }), $(if ($outRegion) { $outRegion } else { 'unknown' })))
        Write-Info ("ASN/Org  : {0}" -f $(if ($outOrg) { $outOrg } else { 'unknown' }))

        $blockedZones = @('CN', 'HK', 'MO', 'RU', 'BY', 'IR', 'KP', 'SY', 'CU')
        if ([string]::IsNullOrWhiteSpace($outCountry)) {
            Write-Warn 'Could not determine country code from ipinfo.io'
        } elseif ($blockedZones -contains $outCountry.ToUpperInvariant()) {
            Write-Fail ("Region '{0}' is restricted by OpenAI -- will trigger 403 or forced verification" -f $outCountry)
        } else {
            Write-Ok ("Region '{0}' is outside major blocked zones" -f $outCountry)
        }

        $dcPattern = 'amazon|aws|google|digitalocean|vultr|linode|akamai|ovh|hetzner|oracle|alibaba|tencent|microsoft|azure|choopa|m247|datacamp'
        if ($outOrg -and ($outOrg -match $dcPattern)) {
            Write-Warn ("Datacenter/Cloud ASN detected ({0}). High risk of triggering Step-up Phone Verification." -f $outOrg)
        } else {
            Write-Ok 'ISP/ASN does not match common high-risk datacenter patterns'
        }
    }
}

# ==============================================================================
# [4/6] Dual-Stack IPv6 Leak Check
# ==============================================================================
Write-Section '4/6' 'IPv6 Leak Detection'

$ipv6Out = ''
if ($script:CurlPath) {
    # Explicitly test direct IPv6 leak without proxy override first (standard dual-stack leak check)
    $ipv6Out = ((& $script:CurlPath -6 -s --max-time 3 https://api64.ipify.org 2>$null) -join '').Trim()
}

if (-not [string]::IsNullOrWhiteSpace($ipv6Out) -and ($ipv6Out -like '*:*')) {
    Write-Warn ("IPv6 outbound traffic is active: {0}" -f (Mask-IpAddress $ipv6Out))
    Write-Info 'Dual-stack leaks can cause region mismatch between IPv4 proxy and direct IPv6.'
} else {
    Write-Ok 'No IPv6 leak detected (IPv6 disabled or blocked on terminal route)'
}

# ==============================================================================
# [5/6] OpenAI Edge Gateway (Cloudflare Trace) & Reachability
# ==============================================================================
Write-Section '5/6' 'OpenAI Edge Gateway & TLS Reachability'

$cfProbe = Invoke-HttpProbe -Uri 'https://chatgpt.com/cdn-cgi/trace' -TimeoutSec 10 -ProxyUri $script:EffectiveProxy
if ($cfProbe.Success -and -not [string]::IsNullOrWhiteSpace($cfProbe.Content)) {
    $cfMap = @{}
    foreach ($line in ($cfProbe.Content -split "`r?`n")) {
        if ($line -match '^([^=]+)=(.*)$') {
            $cfMap[$Matches[1]] = $Matches[2]
        }
    }
    $cfIp = if ($cfMap.ContainsKey('ip')) { $cfMap['ip'] } else { '' }
    $cfLoc = if ($cfMap.ContainsKey('loc')) { $cfMap['loc'] } else { '?' }
    $cfColo = if ($cfMap.ContainsKey('colo')) { $cfMap['colo'] } else { '?' }
    $cfWarp = if ($cfMap.ContainsKey('warp')) { $cfMap['warp'] } else { 'off' }

    Write-Ok ("Cloudflare edge reachable (Colo={0}, Loc={1}, WARP={2})" -f $cfColo, $cfLoc, $cfWarp)
    Write-Info ("Edge-seen IP: {0}" -f (Mask-IpAddress $(if ($cfIp) { $cfIp } else { 'unknown' })))

    if (-not [string]::IsNullOrWhiteSpace($outIp) -and -not [string]::IsNullOrWhiteSpace($cfIp) -and ($outIp -ne $cfIp)) {
        Write-Warn 'Route split detected! ipinfo IP != OpenAI Edge IP (check proxy split-tunnel rules)'
    }
} else {
    Write-Fail 'Failed to reach https://chatgpt.com/cdn-cgi/trace (TLS/network blocked)'
}

$authProbe = Invoke-HttpProbe -Uri 'https://auth.openai.com/' -TimeoutSec 10 -ProxyUri $script:EffectiveProxy
$authCode = $authProbe.StatusCode
if ($authCode -in @(200, 301, 302, 307, 308, 403, 404)) {
    if ($authCode -eq 403) {
        Write-Warn 'auth.openai.com returned HTTP 403 (WAF/Cloudflare challenge active on this IP)'
    } else {
        Write-Ok ("auth.openai.com reachable (HTTP {0})" -f $authCode)
    }
} else {
    Write-Fail ("auth.openai.com unreachable (HTTP {0:D3})" -f $authCode)
}

# ==============================================================================
# [6/6] System Clock Skew Check (OAuth / JWT Integrity)
# ==============================================================================
Write-Section '6/6' 'System Clock Skew (NTP / JWT Check)'

$dateProbe = Invoke-HttpProbe -Uri 'https://api.openai.com' -Method 'HEAD' -TimeoutSec 8 -ProxyUri $script:EffectiveProxy
$serverDate = $dateProbe.DateHeader
if ([string]::IsNullOrWhiteSpace($serverDate)) {
    # Fallback to auth.openai.com or chatgpt.com Date header if api.openai.com HEAD timed out
    if (-not [string]::IsNullOrWhiteSpace($authProbe.DateHeader)) {
        $serverDate = $authProbe.DateHeader
    } elseif (-not [string]::IsNullOrWhiteSpace($cfProbe.DateHeader)) {
        $serverDate = $cfProbe.DateHeader
    }
}

if ([string]::IsNullOrWhiteSpace($serverDate)) {
    Write-Warn 'Could not fetch remote HTTP Date header to verify clock skew'
} else {
    try {
        $remoteUtc = [DateTimeOffset]::Parse($serverDate, [System.Globalization.CultureInfo]::InvariantCulture).ToUniversalTime()
        $localUtc = [DateTimeOffset]::UtcNow
        $absDiff = [int][Math]::Round([Math]::Abs(($localUtc - $remoteUtc).TotalSeconds))
        if ($absDiff -le 30) {
            Write-Ok ("Clock synced with OpenAI edge (skew: {0}s)" -f $absDiff)
        } else {
            Write-Fail ("Clock skew is {0}s (>30s). OAuth state / JWT verification will fail!" -f $absDiff)
        }
    } catch {
        Write-Info ("Remote UTC: {0} (auto-diff unavailable; verify manually)" -f $serverDate)
    }
}

# ==============================================================================
# Diagnostic Summary & Next Steps
# ==============================================================================
Write-Host ''
Write-ColorLine '======================================================================' -Color Cyan
Write-Host -NoNewline 'Summary: '
Write-ColorLine ("{0} PASS" -f $script:PassCount) -Color Green -NoNewline
Write-Host -NoNewline ' | '
Write-ColorLine ("{0} WARN" -f $script:WarnCount) -Color Yellow -NoNewline
Write-Host -NoNewline ' | '
Write-ColorLine ("{0} FAIL" -f $script:FailCount) -Color Red
Write-ColorLine '======================================================================' -Color Cyan

$exitCode = 0
if ($script:FailCount -gt 0) {
    Write-ColorLine '[行动建议] ' -Color Red -NoNewline
    Write-Host '存在阻断项，请先修复上方 [FAIL] 项再执行 codex login 或发送短信验证码，'
    Write-Host '           否则极易触发 403、静默收不到短信或浪费验证次数。'
    $exitCode = 2
} elseif ($script:WarnCount -gt 0) {
    Write-ColorLine '[行动建议] ' -Color Yellow -NoNewline
    Write-Host '当前网络已连通，但存在 [WARN] 风险项（如机房 IP、路由分流、系统代理未同步'
    Write-Host '           或残留 auth.json）。建议先按提示优化，以提高短信验证一次通过率并减少后续掉线。'
    $exitCode = 0
} else {
    Write-ColorLine '[行动建议] ' -Color Green -NoNewline
    Write-Host '环境已达到低风控稳定基线，可放心执行 codex login 完成短信验证并稳定使用 Codex。'
    $exitCode = 0
}
Write-ColorLine '排查手册：https://github.com/betterzhu6-glitch/codex-login-troubleshooter' -Color DarkGray

Wait-BeforeExit
exit $exitCode
