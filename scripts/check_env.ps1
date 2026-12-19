# ==============================================================================
# Codex CLI 登录与网络环境预检工具 (v1.3.0)
# 适用平台 : Windows PowerShell 5.1 / PowerShell 7+
# 自检目的 : 在执行 codex login 及手机短信验证前，提前排查网络与本地环境，
#            确保短信验证一次成功，并保障后续长期稳定使用 Codex CLI。
# 使用方式 : .\scripts\check_env.ps1 [-Redact] [-NoPause] [-Help]
#            -Redact,  -r : 脱敏模式（隐藏真实 IP 与外部扩展链接，适合录屏/提 Issue）
#            -NoPause, -n : 跳过结束停留与交互菜单（适合自动化脚本调用）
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
    Write-Host '用法: .\scripts\check_env.ps1 [-Redact] [-NoPause]'
    Write-Host '  -Redact,  -r   脱敏模式（自动隐藏真实 IP 与外部扩展链接，方便录屏/提 Issue）'
    Write-Host '  -NoPause, -n   运行结束后直接退出，不保持界面（适合自动化脚本）'
    Write-Host ''
    Write-Host '自检目的:'
    Write-Host '  在执行 codex login 和海外手机短信验证前排查风控隐患，提高一次验证通过率，'
    Write-Host '  并保障后续日常编码使用 Codex CLI 的长期稳定性。'
    exit 0
}

# 确保 Windows PowerShell 5.1 启用 TLS 1.2+
try {
    $proto = [Net.SecurityProtocolType]::Tls12
    if ([Enum]::GetNames([Net.SecurityProtocolType]) -contains 'Tls13') {
        $proto = $proto -bor [Net.SecurityProtocolType]::Tls13
    }
    [Net.ServicePointManager]::SecurityProtocol = $proto
} catch {
    # 回退系统默认协议
}

$script:PassCount = 0
$script:WarnCount = 0
$script:FailCount = 0
$script:NoColor = -not [string]::IsNullOrEmpty($env:NO_COLOR)
$script:FixHints = New-Object System.Collections.Generic.List[string]

$script:UtmBase = 'utm_source=github&utm_medium=script_menu&utm_campaign=codex-login-troubleshooter'
$script:SmsOnceUrl = "https://goodshopit.online/products/codex-phone-once-channel-2?$($script:UtmBase)&utm_content=menu-sms-ch2"
$script:Sms30dUrl = "https://goodshopit.online/products/goodshop-openai-pingme-30d?$($script:UtmBase)&utm_content=menu-sms-30d"
$script:PlusDirectUrl = "https://goodshopit.online/products/goodshop-gpt-plus-direct?$($script:UtmBase)&utm_content=menu-gpt-plus"
$script:CodexApiUrl = "https://goodshopit.online/products/goodshop-prodseller-codex10m?$($script:UtmBase)&utm_content=menu-codex-api10m"
$script:ShopCatUrl = "https://goodshopit.online/categories/gpt-recharge?$($script:UtmBase)&utm_content=menu-shop-cat"
$script:GuideUrl = "https://gptwelfare.com/guides/codex-recharge/?$($script:UtmBase)&utm_content=menu-codex-guide"
$script:RepoUrl = 'https://github.com/betterzhu6-glitch/codex-login-troubleshooter'

# ----------------------------- 辅助输出函数 -----------------------------------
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

function Add-FixHint {
    param([string]$Hint)
    if (-not [string]::IsNullOrWhiteSpace($Hint) -and -not $script:FixHints.Contains($Hint)) {
        $script:FixHints.Add($Hint)
    }
}

function Write-Banner {
    $utcNow = [DateTime]::UtcNow.ToString('yyyy-MM-dd HH:mm:ss')
    $osVer = [System.Environment]::OSVersion.VersionString
    $psVer = $PSVersionTable.PSVersion.ToString()
    $redactLabel = if ($Redact) { '已开启（录屏/截图脱敏）' } else { '未开启（标准模式）' }

    Write-ColorLine '======================================================================' -Color Cyan
    Write-ColorLine '        Codex CLI 登录与网络环境自检工具 (v1.3.0 · Windows)' -Color Cyan
    Write-ColorLine '======================================================================' -Color Cyan
    Write-ColorLine ("系统: {0} | PowerShell: {1}" -f $osVer, $psVer) -Color DarkGray
    Write-ColorLine ("UTC时间: {0} | 脱敏模式: {1}" -f $utcNow, $redactLabel) -Color DarkGray
    Write-Host ''
    Write-ColorLine '[自检说明]' -Color Cyan
    Write-Host '  目的：在执行 codex login 及手机短信验证前，先确认网络与本地环境稳定，'
    Write-Host '        避免因 IP 风控、代理分流、IPv6 泄漏或时钟偏差导致收不到码或反复验证，'
    Write-Host '        确保【短信验证一次成功】并保障【后续长期稳定使用 Codex CLI】。'
    Write-ColorLine '  判读：[通过] 符合低风控基线 | [警告] 可用但易触发风控/丢码 | [失败] 需先修复再登录' -Color DarkGray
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
    Write-ColorLine '[通过]' -Color Green -NoNewline
    Write-Host (" {0}" -f $Message)
}

function Write-Warn {
    param([string]$Message)
    $script:WarnCount++
    Write-Host -NoNewline '  '
    Write-ColorLine '[警告]' -Color Yellow -NoNewline
    Write-Host (" {0}" -f $Message)
}

function Write-Fail {
    param([string]$Message)
    $script:FailCount++
    Write-Host -NoNewline '  '
    Write-ColorLine '[失败]' -Color Red -NoNewline
    Write-Host (" {0}" -f $Message)
}

function Write-Info {
    param([string]$Message)
    Write-Host -NoNewline '  '
    Write-ColorLine '[信息]' -Color DarkGray -NoNewline
    Write-Host (" {0}" -f $Message)
}

function Open-BrowserUrl {
    param([string]$Url, [string]$Label)
    try {
        Start-Process $Url | Out-Null
        Write-ColorLine ("  -> 已在默认浏览器打开 {0}: {1}" -f $Label, $Url) -Color Green
    } catch {
        Write-ColorLine ("  -> 自动打开浏览器失败，请手动复制访问: {0}" -f $Url) -Color Yellow
    }
}

function Show-InteractiveMenu {
    $isInteractive = (-not $NoPause) -and [Environment]::UserInteractive
    if ($isInteractive) {
        try {
            if ([Console]::IsInputRedirected) { $isInteractive = $false }
        } catch {
            # 兼容部分宿主环境
        }
    }

    Write-Host ''
    if ($Redact) {
        if ($isInteractive) {
            Write-ColorLine '当前处于脱敏模式（-Redact），已自动隐藏外部扩展链接，界面已保持方便截图/录屏。' -Color DarkGray
            Write-ColorLine '按 Enter 键关闭窗口... (自动化调用可加 -NoPause 跳过停留)' -Color Cyan
            try { $null = Read-Host } catch {}
        }
        return
    }

    Write-ColorLine '----------------------------------------------------------------------' -Color DarkGray
    Write-ColorLine '[一键快捷跳转]（环境调整稳定后，可直接输入序号用浏览器打开）' -Color Cyan
    Write-Host '  [1] Codex 单次接码·渠道2（首次过 add-phone 验证）  : goodshopit.online/products/codex-phone-once-channel-2'
    Write-Host '  [2] Codex/OpenAI 30天独享保号（2条短信·防复验）    : goodshopit.online/products/goodshop-openai-pingme-30d'
    Write-Host '  [3] ChatGPT Plus 本人直充（含 Codex 配额·免密码）  : goodshopit.online/products/goodshop-gpt-plus-direct'
    Write-Host '  [4] Codex API 10M 短期包（跳过手机验证直连编码）   : goodshopit.online/products/goodshop-prodseller-codex10m'
    Write-Host '  [5] Codex 点数加购 & 全部 GPT 现货分类页           : goodshopit.online/categories/gpt-recharge'
    Write-Host '  [6] AI 福利站：Codex/GPT 充值与接码免费图文教程    : gptwelfare.com/guides/codex-recharge/'
    Write-Host ("  [7] GitHub 完整图文排查手册                        : {0}" -f $script:RepoUrl)
    if ($isInteractive) {
        Write-ColorLine '  [Enter] 直接关闭当前窗口' -Color DarkGray
    }
    Write-ColorLine '----------------------------------------------------------------------' -Color DarkGray

    if (-not $isInteractive) { return }

    while ($true) {
        try {
            $choice = Read-Host '请输入 1~7 一键跳转浏览器，或直接按 Enter 退出'
        } catch {
            break
        }
        if ([string]::IsNullOrWhiteSpace($choice)) { break }
        switch ($choice.Trim().ToLowerInvariant()) {
            '1' { Open-BrowserUrl -Url $script:SmsOnceUrl -Label 'Codex 单次接码·渠道2' }
            '2' { Open-BrowserUrl -Url $script:Sms30dUrl -Label 'Codex/OpenAI 30天独享保号' }
            '3' { Open-BrowserUrl -Url $script:PlusDirectUrl -Label 'ChatGPT Plus 本人直充' }
            '4' { Open-BrowserUrl -Url $script:CodexApiUrl -Label 'Codex API 10M 短期包' }
            '5' { Open-BrowserUrl -Url $script:ShopCatUrl -Label 'GoodShopit GPT/Codex 全部现货' }
            '6' { Open-BrowserUrl -Url $script:GuideUrl -Label 'AI 福利站 Codex/GPT 图文教程' }
            '7' { Open-BrowserUrl -Url $script:RepoUrl -Label 'GitHub 完整排查手册' }
            'q' { return }
            '0' { return }
            default {
                Write-ColorLine '  输入无效，请输入 1~7，或直接按 Enter 键关闭窗口。' -Color Yellow
            }
        }
    }
}

function Mask-IpAddress {
    param([string]$Ip)
    if ([string]::IsNullOrWhiteSpace($Ip) -or $Ip -eq 'unknown') {
        return '未知'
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
        # 忽略注册表读取异常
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
        $req.UserAgent = 'codex-login-troubleshooter/1.3.0'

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
            } catch {}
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
# [1/7] Codex CLI、auth.json 与 config.toml 配置检查
# ==============================================================================
Write-Section '1/7' 'Codex CLI、auth.json 与 config.toml 配置检查'

$codexCmd = Get-Command 'codex' -ErrorAction SilentlyContinue
if ($codexCmd) {
    $codexVer = (& $codexCmd.Source --version 2>$null | Select-Object -First 1)
    if ([string]::IsNullOrWhiteSpace($codexVer)) { $codexVer = '未知版本' }
    Write-Ok ("已检测到 codex 命令: {0} ({1})" -f $codexCmd.Source, $codexVer)
} else {
    Write-Warn '未在 PATH 中检测到 codex CLI（若仅提前检测网络环境可忽略）'
    Add-FixHint '【安装 CLI】若尚未安装 Codex CLI，请在安装 Node.js 后执行：npm i -g @openai/codex，完成后重启终端。'
}

$codexDir = Join-Path $HOME '.codex'
if (Test-Path $codexDir) {
    Write-Info ("已检测到配置目录: {0}" -f $codexDir)
    $authFile = Join-Path $codexDir 'auth.json'
    if (Test-Path $authFile) {
        $authRaw = Get-Content -Path $authFile -Raw -ErrorAction SilentlyContinue
        if ([string]::IsNullOrWhiteSpace($authRaw)) {
            Write-Warn '~/.codex/auth.json 为空文件（易导致登录死循环或 missing chatgpt_account_id）'
            Add-FixHint '【清理损坏缓存】移除空 auth.json 后重登：Move-Item "$HOME\.codex\auth.json" "$HOME\.codex\auth.json.bak" -Force'
        } else {
            try {
                $null = $authRaw | ConvertFrom-Json
                if ($authRaw -notmatch 'chatgpt_account_id|account_id|OPENAI_API_KEY') {
                    Write-Warn '~/.codex/auth.json 缺少 account_id 字段，若出现 missing chatgpt_account_id 或反复回跳建议清理重登'
                } else {
                    Write-Warn '检测到历史 OAuth 缓存 (~/.codex/auth.json)，若登录反复跳转建议先备份清理'
                }
            } catch {
                Write-Fail '~/.codex/auth.json JSON 格式已损坏，将直接导致登录态无法写入'
                Add-FixHint '【修复损坏 auth.json】立即备份移除损坏文件：Move-Item "$HOME\.codex\auth.json" "$HOME\.codex\auth.json.bak" -Force，再重新执行 codex login。'
            }
            Add-FixHint '【清理旧缓存】若登录死循环或报错，先备份移除旧凭证再重登：Move-Item "$HOME\.codex\auth.json" "$HOME\.codex\auth.json.bak" -Force'
        }
    } else {
        Write-Ok '未发现残留的 ~/.codex/auth.json 缓存文件'
    }
    $cfgFile = Join-Path $codexDir 'config.toml'
    if (Test-Path $cfgFile) {
        $cfgText = Get-Content -Path $cfgFile -Raw -ErrorAction SilentlyContinue
        if ($cfgText -and ($cfgText -match '(?m)^\s*(base_url|env_key|model_provider)\s*=')) {
            Write-Warn '~/.codex/config.toml 包含自定义 base_url / env_key / model_provider（使用 ChatGPT Plus 登录时请核对是否冲突）'
            Add-FixHint '【核对 config.toml】若改回官方 ChatGPT Plus 账号登录，请检查并注释 ~/.codex/config.toml 中自定义的第三方 model_provider / base_url 段。'
        } else {
            Write-Ok '已检测到 ~/.codex/config.toml，未发现明显的自定义 API 覆盖冲突'
        }
    }
} else {
    Write-Ok '本地状态干净：~/.codex 目录尚未初始化，无历史缓存干扰'
}

# ==============================================================================
# [2/7] OAuth 本地回调端口 (localhost:1455) 占用检测
# ==============================================================================
Write-Section '2/7' 'OAuth 本地回调端口 (localhost:1455) 占用检测'

$port1455Pids = New-Object System.Collections.Generic.List[int]
try {
    $conns = Get-NetTCPConnection -LocalPort 1455 -State Listen -ErrorAction Stop
    foreach ($c in $conns) {
        if ($c.OwningProcess -and -not $port1455Pids.Contains([int]$c.OwningProcess)) {
            $port1455Pids.Add([int]$c.OwningProcess)
        }
    }
} catch {
    $nsOut = (netstat -ano 2>$null) | Select-String -Pattern ':1455\s+.*LISTENING\s+(\d+)'
    foreach ($m in $nsOut) {
        if ($m.Line -match 'LISTENING\s+(\d+)') {
            $pidNum = [int]$Matches[1]
            if (-not $port1455Pids.Contains($pidNum)) { $port1455Pids.Add($pidNum) }
        }
    }
}

if ($port1455Pids.Count -gt 0) {
    $procDesc = @()
    foreach ($pidVal in $port1455Pids) {
        $pObj = Get-Process -Id $pidVal -ErrorAction SilentlyContinue
        $pName = if ($pObj) { $pObj.ProcessName } else { 'unknown' }
        $procDesc += ("{0} (PID={1})" -f $pName, $pidVal)
    }
    Write-Warn ("检测到本地端口 1455 已被占用：{0}，可能导致 codex login 回调失败或卡死" -f ($procDesc -join ', '))
    Add-FixHint ("【释放 1455 回调端口】先结束残留占用进程再执行 codex login：Stop-Process -Id {0} -Force" -f ($port1455Pids -join ','))
} else {
    Write-Ok '本地回调端口 1455 空闲（OAuth 登录回调无端口冲突）'
}

# ==============================================================================
# [3/7] 代理与环境变量检查
# ==============================================================================
Write-Section '3/7' '代理与环境变量检查'

$shellProxyActive = $false
foreach ($varName in @('HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY')) {
    $val = [Environment]::GetEnvironmentVariable($varName)
    if (-not [string]::IsNullOrWhiteSpace($val)) {
        $shellProxyActive = $true
        Write-Info ("终端环境变量 {0}={1}" -f $varName, (Sanitize-ProxyUrl $val))
    }
}

$winProxyEnabled = $false
try {
    $inetSettings = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
    if ($inetSettings.ProxyEnable -eq 1 -and -not [string]::IsNullOrWhiteSpace($inetSettings.ProxyServer)) {
        $winProxyEnabled = $true
        Write-Info ("Windows 系统代理 (WinINET): {0}" -f (Sanitize-ProxyUrl $inetSettings.ProxyServer))
    } elseif (-not [string]::IsNullOrWhiteSpace($inetSettings.AutoConfigURL)) {
        Write-Info ("Windows 自动配置脚本 (PAC): {0}" -f $inetSettings.AutoConfigURL)
    }
} catch {}

if ($shellProxyActive) {
    $noProxyVal = [Environment]::GetEnvironmentVariable('NO_PROXY')
    if ([string]::IsNullOrWhiteSpace($noProxyVal)) {
        $noProxyVal = [Environment]::GetEnvironmentVariable('no_proxy')
    }
    if ($noProxyVal -and ($noProxyVal -like '*localhost*') -and ($noProxyVal -like '*127.0.0.1*')) {
        Write-Ok 'NO_PROXY 已放行本机回环地址（可避免 OAuth 登录回调卡死）'
    } else {
        Write-Warn '已设置终端代理，但 NO_PROXY 未放行 localhost / 127.0.0.1'
        Write-Info '修复命令: $env:NO_PROXY = "localhost,127.0.0.1,::1"'
        Add-FixHint '【放行本地回调】执行：$env:NO_PROXY = "localhost,127.0.0.1,::1"，防止浏览器登录成功但终端回调报 Connection Refused。'
    }
} elseif ($winProxyEnabled) {
    Write-Warn 'Windows 系统代理已开启，但终端未设置代理环境变量（未开 TUN 模式时 CLI 可能绕过代理直连）'
    Write-Info ('临时同步命令: $env:HTTPS_PROXY = "{0}"; $env:NO_PROXY = "localhost,127.0.0.1,::1"' -f (Sanitize-ProxyUrl $script:EffectiveProxy))
    Add-FixHint ('【对齐终端与浏览器代理】推荐在代理客户端开启 TUN / 虚拟网卡模式（最稳）；或在执行 codex login 前先运行：$env:HTTPS_PROXY="{0}"; $env:NO_PROXY="localhost,127.0.0.1,::1"' -f (Sanitize-ProxyUrl $script:EffectiveProxy))
} else {
    Write-Info '未检测到终端或系统代理环境变量（当前依赖系统 TUN 模式或直连路由）'
}

$apiKey = [Environment]::GetEnvironmentVariable('OPENAI_API_KEY')
if (-not [string]::IsNullOrWhiteSpace($apiKey)) {
    $keyLen = $apiKey.Length
    if ($keyLen -ge 10) {
        $keyPreview = ("{0}****..." -f $apiKey.Substring(0, 7))
    } else {
        $keyPreview = '****'
    }
    Write-Ok ("已配置 OPENAI_API_KEY ({0}, 长度={1})，可直接以 API Token 模式运行" -f $keyPreview, $keyLen)
} else {
    Write-Info '未配置 OPENAI_API_KEY（当前将使用浏览器交互式 OAuth 登录模式）'
}

$baseUrl = [Environment]::GetEnvironmentVariable('OPENAI_BASE_URL')
if (-not [string]::IsNullOrWhiteSpace($baseUrl)) {
    Write-Info ("已配置自定义网关 OPENAI_BASE_URL={0}" -f $baseUrl)
}

# ==============================================================================
# [4/7] 出口 IPv4、归属地与 ASN 风控评估
# ==============================================================================
Write-Section '4/7' '出口 IPv4、归属地与 ASN 风控评估'

$outIp = ''
$outCountry = ''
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
    Write-Fail '无法通过 IPv4 访问 ipinfo.io（请检查代理节点是否可用或开启 TUN 模式）'
    Add-FixHint '【修复网络连通性】当前终端无法正常出网，请先确认代理节点在线并开启全局/TUN 模式后再重新自检。'
} else {
    $ipData = $null
    try {
        $ipData = $ipInfoRaw | ConvertFrom-Json
    } catch {
        $ipData = $null
    }

    if (-not $ipData) {
        Write-Warn 'ipinfo.io 返回了非 JSON 数据（可能被限流或中间拦截）'
    } else {
        $outIp = if ($ipData.PSObject.Properties['ip']) { [string]$ipData.ip } else { '' }
        $outCountry = if ($ipData.PSObject.Properties['country']) { [string]$ipData.country } else { '' }
        $outRegion = if ($ipData.PSObject.Properties['region']) { [string]$ipData.region } else { '' }
        $outOrg = if ($ipData.PSObject.Properties['org']) { [string]$ipData.org } else { '' }

        Write-Info ("出口 IP  : {0}" -f (Mask-IpAddress $outIp))
        Write-Info ("归属地区 : {0} ({1})" -f ($(if ($outCountry) { $outCountry } else { '未知' }), $(if ($outRegion) { $outRegion } else { '未知' })))
        Write-Info ("运营商   : {0}" -f $(if ($outOrg) { $outOrg } else { '未知' }))

        $blockedZones = @('CN', 'HK', 'MO', 'RU', 'BY', 'IR', 'KP', 'SY', 'CU')
        if ([string]::IsNullOrWhiteSpace($outCountry)) {
            Write-Warn '未能识别出口国家代码，请人工核对代理节点地区'
        } elseif ($blockedZones -contains $outCountry.ToUpperInvariant()) {
            Write-Fail ("当前地区 '{0}' 属于 OpenAI 受限区域，将直接触发 403 或拦截发码" -f $outCountry)
            Add-FixHint ("【更换受支持地区】当前出口地区为 {0}（受限区），请切换至美国 (US)、日本 (JP)、新加坡 (SG) 或英国 (UK) 等受支持节点。" -f $outCountry)
        } else {
            Write-Ok ("出口地区 '{0}' 属于 OpenAI 正常支持服务区" -f $outCountry)
        }

        $dcPattern = 'amazon|aws|google|digitalocean|vultr|linode|akamai|ovh|hetzner|oracle|alibaba|tencent|microsoft|azure|choopa|m247|datacamp'
        if ($outOrg -and ($outOrg -match $dcPattern)) {
            Write-Warn ("检测到数据中心/云厂商机房 ASN ({0})，较易触发手机验证或收不到短信" -f $outOrg)
            Add-FixHint '【降低 IP 风控】当前为机房共享 IP 段，建议切换纯净住宅/原生 ISP 节点后再发送短信验证码，以减少静默丢码。'
        } else {
            Write-Ok '运营商 ASN 未命中常见高危共享机房特征，纯净度良好'
        }
    }
}

# ==============================================================================
# [5/7] IPv6 双栈泄漏检测
# ==============================================================================
Write-Section '5/7' 'IPv6 双栈泄漏检测'

$ipv6Out = ''
if ($script:CurlPath) {
    $ipv6Out = ((& $script:CurlPath -6 -s --max-time 3 https://api64.ipify.org 2>$null) -join '').Trim()
}

if (-not [string]::IsNullOrWhiteSpace($ipv6Out) -and ($ipv6Out -like '*:*')) {
    Write-Warn ("检测到直连 IPv6 出口流量活跃: {0}" -f (Mask-IpAddress $ipv6Out))
    Write-Info 'IPv4 走代理而 IPv6 走直连会导致地区冲突，容易触发二次风控。'
    Add-FixHint '【关闭 IPv6 泄漏】在 Windows 网卡属性中取消勾选「Internet 协议版本 6 (TCP/IPv6)」，或在代理客户端中关闭 IPv6 分流。'
} else {
    Write-Ok '未检测到本机 IPv6 双栈泄漏（路由纯净）'
}

# ==============================================================================
# [6/7] OpenAI 边缘网关与路由一致性检测
# ==============================================================================
Write-Section '6/7' 'OpenAI 边缘网关与路由一致性检测'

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

    Write-Ok ("Cloudflare 边缘节点连通正常（机房={0}，识别地区={1}，WARP={2}）" -f $cfColo, $cfLoc, $cfWarp)
    Write-Info ("OpenAI 侧看到的出口 IP: {0}" -f (Mask-IpAddress $(if ($cfIp) { $cfIp } else { 'unknown' })))

    if (-not [string]::IsNullOrWhiteSpace($outIp) -and -not [string]::IsNullOrWhiteSpace($cfIp) -and ($outIp -ne $cfIp)) {
        if (-not [string]::IsNullOrWhiteSpace($outCountry) -and $cfLoc -ne '?' -and ($outCountry.ToUpperInvariant() -ne $cfLoc.ToUpperInvariant())) {
            Write-Warn ("检测到跨国路由分流！常规出口为 {0}，而访问 OpenAI 实际落点为 {1}（极易触发验证失败或掉线）" -f $outCountry, $cfLoc)
        } else {
            Write-Warn '检测到代理路由分流！ipinfo 出口 IP 与 OpenAI 边缘识别 IP 不一致（或代理节点出口走了 IPv6）'
        }
        Add-FixHint '【修复路由分流（强烈建议）】将代理切换为「全局模式」或固定规则，把 openai.com / chatgpt.com / auth.openai.com 统一锁定到同一纯净节点，并优先关闭代理软件的 IPv6 出口，使两端归属地与 IP 完全一致。'
    }
} else {
    Write-Fail '无法连通 https://chatgpt.com/cdn-cgi/trace（TLS 被阻断或代理节点超时）'
    Add-FixHint '【修复 OpenAI 连通性】当前节点无法访问 chatgpt.com，请更换延迟更低、支持 OpenAI 解锁的节点后重试。'
}

$authProbe = Invoke-HttpProbe -Uri 'https://auth.openai.com/' -TimeoutSec 10 -ProxyUri $script:EffectiveProxy
$authCode = $authProbe.StatusCode
if ($authCode -in @(200, 301, 302, 307, 308, 403, 404)) {
    if ($authCode -eq 403) {
        Write-Warn 'auth.openai.com 返回 HTTP 403（当前 IP 触发了 Cloudflare WAF 人机拦截）'
        Add-FixHint '【解除 403 拦截】auth.openai.com 对当前 IP 触发了 WAF 拦截，请更换更纯净的节点并等待 5~15 分钟后再登录。'
    } else {
        Write-Ok ("登录鉴权网关 auth.openai.com 连通正常（HTTP {0}）" -f $authCode)
    }
} else {
    Write-Fail ("无法访问登录网关 auth.openai.com（HTTP {0:D3}）" -f $authCode)
    Add-FixHint '【修复登录网关访问】auth.openai.com 不可达，请检查代理规则是否包含 openai.com 全域名。'
}

# ==============================================================================
# [7/7] 系统时钟偏移检测（NTP / JWT）
# ==============================================================================
Write-Section '7/7' '系统时钟偏移检测（NTP / JWT 校验）'

$dateProbe = Invoke-HttpProbe -Uri 'https://api.openai.com' -Method 'HEAD' -TimeoutSec 8 -ProxyUri $script:EffectiveProxy
$serverDate = $dateProbe.DateHeader
if ([string]::IsNullOrWhiteSpace($serverDate)) {
    if (-not [string]::IsNullOrWhiteSpace($authProbe.DateHeader)) {
        $serverDate = $authProbe.DateHeader
    } elseif (-not [string]::IsNullOrWhiteSpace($cfProbe.DateHeader)) {
        $serverDate = $cfProbe.DateHeader
    }
}

if ([string]::IsNullOrWhiteSpace($serverDate)) {
    Write-Warn '未能获取到远端 HTTP Date 时间头，请手动确认系统时间是否准确'
} else {
    try {
        $remoteUtc = [DateTimeOffset]::Parse($serverDate, [System.Globalization.CultureInfo]::InvariantCulture).ToUniversalTime()
        $localUtc = [DateTimeOffset]::UtcNow
        $absDiff = [int][Math]::Round([Math]::Abs(($localUtc - $remoteUtc).TotalSeconds))
        if ($absDiff -le 30) {
            Write-Ok ("系统时钟与 OpenAI 服务端同步正常（误差: {0} 秒）" -f $absDiff)
        } else {
            Write-Fail ("系统时钟偏差达 {0} 秒（超过 30 秒阈值），OAuth/JWT 令牌校验必败！" -f $absDiff)
            Add-FixHint '【校准系统时间】打开 Windows「设置 -> 时间和语言 -> 日期和时间」，开启「自动设置时间」并点击「立即同步」。'
        }
    } catch {
        Write-Info ("远端 UTC 时间: {0}（请手动核对本机时间）" -f $serverDate)
    }
}

# ==============================================================================
# 诊断汇总、针对性优化方案与一键跳转
# ==============================================================================
Write-Host ''
Write-ColorLine '======================================================================' -Color Cyan
Write-Host -NoNewline '检测汇总：'
Write-ColorLine ("{0} 通过" -f $script:PassCount) -Color Green -NoNewline
Write-Host -NoNewline ' | '
Write-ColorLine ("{0} 警告" -f $script:WarnCount) -Color Yellow -NoNewline
Write-Host -NoNewline ' | '
Write-ColorLine ("{0} 失败" -f $script:FailCount) -Color Red
Write-ColorLine '======================================================================' -Color Cyan

$exitCode = 0
if ($script:FailCount -gt 0) {
    Write-ColorLine '[综合结论] ' -Color Red -NoNewline
    Write-Host '存在阻断项，请先按下方步骤修复 [失败] 项后再尝试 codex login 与发送短信验证码，'
    Write-Host '           否则极易触发 403、静默收不到短信或浪费验证次数。'
    $exitCode = 2
} elseif ($script:WarnCount -gt 0) {
    Write-ColorLine '[综合结论] ' -Color Yellow -NoNewline
    Write-Host '基础网络已连通，但存在 [警告] 风险项。建议先按下方方案完成优化后再发验证码，'
    Write-Host '           可显著提升【短信验证一次通过率】并保障【后续 Codex 长期稳定不掉线】。'
    $exitCode = 0
} else {
    Write-ColorLine '[综合结论] ' -Color Green -NoNewline
    Write-Host '环境已达到低风控稳定基线，可放心执行 codex login 完成短信验证并稳定使用 Codex！'
    $exitCode = 0
}

if ($script:FixHints.Count -gt 0) {
    Write-Host ''
    Write-ColorLine '[针对性优化方案]（按顺序处理即可快速达标）' -Color Yellow
    $idx = 1
    foreach ($hint in $script:FixHints) {
        Write-Host ("  {0}. {1}" -f $idx, $hint)
        $idx++
    }
}

if ($Redact) {
    Write-ColorLine ("排查手册：{0}" -f $script:RepoUrl) -Color DarkGray
}

Show-InteractiveMenu
exit $exitCode
