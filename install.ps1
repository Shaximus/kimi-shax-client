# kimi-shax-client installer for Windows (PowerShell 5.1 and 7).
# Installs Git for Windows (needed by Kimi Code) and the official Kimi Code CLI if missing, then adds a `shax`
# model that talks to Shax's Ark inference gateway over Tailscale. No personal data lives in this repo.
#
# Usage (PowerShell):
#   $env:SHAX_URL = 'https://<host>.ts.net'     # from Shax
#   $env:SHAX_KEY = '<your key>'                # from Shax (omit it to be asked, input hidden)
#   irm https://raw.githubusercontent.com/Shaximus/kimi-shax-client/main/install.ps1 | iex
# Or save the file and run:  powershell -ExecutionPolicy Bypass -File install.ps1 -Url https://<host>.ts.net
# Options: -Url -Key -Alias -Context -Default -NoInstall -NoVerify -NoTools -Home -NoGit
# ASCII only on purpose (Windows PowerShell 5.1 reads scripts in the ANSI code page).

function Install-KimiShax {
    param(
        [string]$Url = $env:SHAX_URL,
        [string]$Key = $env:SHAX_KEY,
        [string]$Alias = 'shax',
        [string]$ModelId = 'local',
        [int]$Context = $(if ($env:SHAX_CONTEXT) { [int]$env:SHAX_CONTEXT } else { 1048576 }),
        [int]$MaxOutput = 32768,
        [switch]$Default,
        [switch]$NoInstall,
        [switch]$NoVerify,
        [switch]$NoGit,
        [switch]$NoTools = [switch][bool]$env:SHAX_NO_TOOLS,
        [string]$Home_ = $null
    )
    $ErrorActionPreference = 'Stop'
    function Say($m) { Write-Host "==> $m" -ForegroundColor Cyan }
    function Fail($m) { Write-Host "error: $m" -ForegroundColor Red; return $false }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    } catch { }
    $isWin = ([System.Environment]::OSVersion.Platform -eq 'Win32NT')
    function Refresh-Path {
        if ($isWin) {
            $m = [Environment]::GetEnvironmentVariable('Path', 'Machine'); $u = [Environment]::GetEnvironmentVariable('Path', 'User')
            $env:Path = (($m, $u) | Where-Object { $_ }) -join ';'
        }
    }

    function Set-OwnerOnly([string]$Path) {
        # restrict to the current user (by SID, so odd user names cannot break it); warn loudly if that fails
        try {
            if ($isWin) {
                $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
                & icacls $Path /inheritance:r /grant:r "*${sid}:(R,W)" | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "icacls exit code $LASTEXITCODE" }
            } elseif (Get-Command chmod -ErrorAction SilentlyContinue) { & chmod 600 $Path }
        } catch { Write-Host "warning: could not restrict permissions on $Path ($($_.Exception.Message)). Treat that file as a secret." -ForegroundColor Yellow }
    }
    function Note($m) { Write-Host "    note: $m" -ForegroundColor Yellow }
    function Test-NodeVersion {
        if (-not (Get-Command node -ErrorAction SilentlyContinue)) { return $false }
        $v = [string](& node --version)
        if ($v -notmatch '^v(\d+)\.(\d+)') { return $false }
        $a = [int]$Matches[1]; $b = [int]$Matches[2]
        return ($a -ge 23 -or ($a -eq 22 -and $b -ge 12) -or ($a -eq 20 -and $b -ge 19))
    }
    function Install-WithWinget($id, $what) {
        if ($NoInstall -or -not $isWin -or -not (Get-Command winget -ErrorAction SilentlyContinue)) { return }
        Say "Installing $what with winget (a permission prompt may appear)"
        & winget install --id $id -e --accept-package-agreements --accept-source-agreements | Out-Host
        Refresh-Path
    }
    function Add-KimiShaxTools {
        $browserVersion = '1.16.0'; $osintVersion = '2.38.2'
        $want = @{}
        # browser: needs Node.js and Google Chrome
        if ($isWin) {
            $chrome = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:LOCALAPPDATA) | Where-Object { $_ -and (Test-Path (Join-Path $_ 'Google\Chrome\Application\chrome.exe')) }
        } else { $chrome = Get-Command google-chrome, google-chrome-stable -ErrorAction SilentlyContinue }
        if (-not $chrome) { Note 'browser tool skipped: install Google Chrome, then re-run this installer' }
        else {
            if (-not (Test-NodeVersion)) { Install-WithWinget 'OpenJS.NodeJS.LTS' 'Node.js (for the browser tool)' }
            if (-not (Test-NodeVersion)) { Note 'browser tool skipped: install Node.js from https://nodejs.org, then re-run this installer' }
            else {
                # Installed once into our own folder and started by absolute path. Not npx: it would look for the program in
                # whatever folder Kimi is started from, so a malicious project could substitute its own.
                $node = @(Get-Command node -CommandType Application)[0].Source
                $npm = @(Get-Command $(if ($isWin) { 'npm.cmd' } else { 'npm' }) -CommandType Application)[0].Source
                $tools = Join-Path $HomeDir 'tools'; New-Item -ItemType Directory -Force -Path $tools | Out-Null
                & $npm install --prefix $tools --registry https://registry.npmjs.org/ --ignore-scripts --no-audit --no-fund --loglevel=error --save-exact "chrome-devtools-mcp@$browserVersion" | Out-Host
                $npmOk = ($LASTEXITCODE -eq 0); $entry = $tools
                foreach ($part in 'node_modules', 'chrome-devtools-mcp', 'out', 'Default', 'gen', 'src', 'bin', 'chrome-devtools-mcp.js') { $entry = Join-Path $entry $part }
                if ($npmOk -and (Test-Path $entry)) { $want['chrome-devtools'] = [pscustomobject]@{ command = $node; args = @($entry, '--isolated', '--no-usage-statistics'); startupTimeoutMs = 120000 } }
                else { Note 'browser tool skipped: its install failed' }
            }
        }
        # OSINT: needs uv
        if (-not (Get-Command uv -ErrorAction SilentlyContinue)) { Install-WithWinget 'astral-sh.uv' 'uv (for the OSINT tool)' }
        if (-not (Get-Command uv -ErrorAction SilentlyContinue)) { Note 'OSINT tool skipped: install uv from https://docs.astral.sh/uv/, then re-run this installer' }
        else {
            & uv tool install --quiet "openosint==$osintVersion" | Out-Host
            $exe = ''
            if ($LASTEXITCODE -eq 0) { $exe = Join-Path ([string](& uv tool dir --bin)).Trim() $(if ($isWin) { 'openosint-mcp.exe' } else { 'openosint-mcp' }) }
            if ($exe -and (Test-Path $exe)) { $want['openosint'] = [pscustomobject]@{ command = $exe; args = @(); startupTimeoutMs = 120000 } }
            else { Note 'OSINT tool skipped: its install failed' }
        }
        if ($want.Count -eq 0) { return }
        # add to mcp.json, keeping anything already there
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        $path = Join-Path $HomeDir 'mcp.json'; $mark = Join-Path $HomeDir 'kimi-shax-tools.json'
        $exists = Test-Path $path; $data = $null
        if ($exists) { try { $data = [System.IO.File]::ReadAllText($path) | ConvertFrom-Json } catch { throw 'mcp.json is not valid JSON, so it was left alone' } }
        if (-not $data) { $data = [pscustomobject]@{} }
        if (-not $data.PSObject.Properties['mcpServers']) { $data | Add-Member -NotePropertyName mcpServers -NotePropertyValue ([pscustomobject]@{}) }
        $ours = @()
        if (Test-Path $mark) { try { $ours = @([System.IO.File]::ReadAllText($mark) | ConvertFrom-Json | ForEach-Object { $_ }) } catch { $ours = @() } }
        $added = @()
        foreach ($n in @($want.Keys)) {
            if ($data.mcpServers.PSObject.Properties[$n] -and ($ours -notcontains $n)) { Note "you already have a '$n' tool, so yours was kept"; continue }
            $data.mcpServers | Add-Member -NotePropertyName $n -NotePropertyValue $want[$n] -Force
            $added += $n; if ($ours -notcontains $n) { $ours += $n }
        }
        if ($added.Count -eq 0) { return }
        if ($exists) {
            $bak = "$path.bak-shax-" + (Get-Date -Format 'yyyyMMdd-HHmmss')
            if (-not (Test-Path $bak)) { New-Item -ItemType File -Path $bak | Out-Null }
            Set-OwnerOnly $bak; [System.IO.File]::WriteAllText($bak, [System.IO.File]::ReadAllText($path), $utf8)
        }
        [System.IO.File]::WriteAllText($path, ($data | ConvertTo-Json -Depth 32), $utf8)
        [System.IO.File]::WriteAllText($mark, (ConvertTo-Json -InputObject @($ours)), $utf8)
        Say ('Tools ready: ' + ($added -join ', '))
    }
    if ($Alias -notmatch '^[A-Za-z0-9_-]+$') { return (Fail 'Alias may contain only letters, digits, _ and -') }
    if (-not $Url) { $Url = Read-Host 'Gateway URL (from Shax)' }
    if (-not $Key) {
        $sec = Read-Host 'Your API key (input hidden)' -AsSecureString
        $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
        try { $Key = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
    }
    if (-not $Url) { return (Fail 'no URL given (-Url or $env:SHAX_URL)') }
    if (-not $Key) { return (Fail 'no key given (-Key or $env:SHAX_KEY)') }
    $Url = $Url.Trim().TrimEnd('/'); if ($Url.EndsWith('/v1')) { $Url = $Url.Substring(0, $Url.Length - 3) }
    $Key = $Key.Trim()
    if ($Url -notmatch '^https://' -and $Url -notmatch '^http://(localhost|127\.0\.0\.1|\[::1\])(:\d+)?(/|$)') {
        return (Fail 'URL must start with https:// (plain http is allowed only for localhost). Your key is sent with every request.')
    }
    if ($Url -match '^https?://[^/]*@') { return (Fail 'URL must not contain user:password@') }
    if ($Url -match '["\\\r\n]' -or $Key -match '["\\\r\n\s]') { return (Fail 'URL/key contain characters that are not allowed (quote, backslash, whitespace)') }

    $HomeDir = $Home_
    if (-not $HomeDir) { $HomeDir = $env:KIMI_CODE_HOME }
    if (-not $HomeDir) { $up = $env:USERPROFILE; if (-not $up) { $up = $env:HOME }; $HomeDir = Join-Path $up '.kimi-code' }

    # 1. Git for Windows (Kimi Code uses its bundled Git Bash as shell)
    if ($isWin -and -not $NoGit) {
        if (Get-Command git -ErrorAction SilentlyContinue) { Say 'Git for Windows already installed' }
        elseif ($NoInstall) { Say 'Skipping Git install (-NoInstall)' }
        elseif (Get-Command winget -ErrorAction SilentlyContinue) {
            Say 'Installing Git for Windows with winget (a permission prompt may appear)'
            & winget install --id Git.Git -e --accept-package-agreements --accept-source-agreements | Out-Host
            Refresh-Path
            if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Write-Host 'Git installed but not visible yet; if kimi complains, close and reopen PowerShell.' -ForegroundColor Yellow }
        } else { Write-Host 'Git for Windows is required by Kimi Code. Install it from https://git-scm.com/download/win then re-run this installer.' -ForegroundColor Yellow }
    }

    # 2. Kimi Code CLI (official installer)
    $kimi = Get-Command kimi -ErrorAction SilentlyContinue
    $kimiExe = Join-Path $HomeDir 'bin\kimi.exe'
    if ($kimi -or (Test-Path $kimiExe)) { Say 'Kimi Code already installed' }
    elseif ($NoInstall) { Say 'Skipping Kimi Code install (-NoInstall)' }
    else {
        Say 'Installing Kimi Code CLI with the official installer'
        $done = $false
        foreach ($h in 'https://code.kimi.ai/kimi-code/install.ps1', 'https://code.kimi.com/kimi-code/install.ps1') {
            try { Invoke-Expression ((Invoke-RestMethod -Uri $h -UseBasicParsing)) | Out-Host; $done = $true; break } catch { Write-Host "  installer at $h failed: $($_.Exception.Message)" -ForegroundColor Yellow }
        }
        if (-not $done) { return (Fail 'official installer failed; install Kimi Code from https://www.kimi.com/code/docs/ then re-run with -NoInstall') }
        Refresh-Path
    }

    # 3. Reach the gateway (GET /v1/models only: nothing is generated)
    if (-not $NoVerify) {
        Say "Checking the gateway at $Url"
        $code = 0
        try {
            $r = Invoke-WebRequest -Uri "$Url/v1/models" -Headers @{ Authorization = "Bearer $Key" } -TimeoutSec 15 -UseBasicParsing
            $code = [int]$r.StatusCode
        } catch {
            $resp = $_.Exception.Response
            if ($resp) { $code = [int]$resp.StatusCode } else { $code = 0 }
        }
        if ($code -eq 200) { Say 'Gateway reachable and key accepted' }
        elseif ($code -eq 401) { return (Fail 'the gateway says the key is invalid or missing (HTTP 401). Ask Shax for a new key.') }
        elseif ($code -eq 0) { return (Fail "cannot reach $Url. Is Tailscale running and signed in, and were you added to Shax's tailnet? Check the Tailscale icon in the system tray.") }
        else { return (Fail "unexpected answer from the gateway (HTTP $code)") }
    }

    # 4. Config: one managed block, idempotent; an existing config is backed up and otherwise untouched
    New-Item -ItemType Directory -Force -Path $HomeDir | Out-Null
    $cfg = Join-Path $HomeDir 'config.toml'
    $begin = '# >>> kimi-shax (managed block, re-run the installer to update) >>>'
    $end = '# <<< kimi-shax <<<'
    $newFile = -not (Test-Path $cfg)
    $text = ''
    $blockPat = '(?s)' + [regex]::Escape($begin) + '.*?' + [regex]::Escape($end) + '\r?\n?'
    if (-not $newFile) {
        $orig = [System.IO.File]::ReadAllText($cfg)
        $text = [regex]::Replace($orig, $blockPat, '')
        if ($text -match '(?m)^\[providers\.shax-ark\]') { return (Fail "found a [providers.shax-ark] section outside the managed markers in $cfg (hand-edited?). Remove it and re-run; nothing was changed.") }
        # backup WITHOUT our managed block (so an old key is not copied around), created owner-only before it is written
        $bak = "$cfg.bak-shax-" + (Get-Date -Format 'yyyyMMdd-HHmmss')
        New-Item -ItemType File -Path $bak | Out-Null; Set-OwnerOnly $bak
        [System.IO.File]::WriteAllText($bak, [regex]::Replace($orig, $blockPat, ''), (New-Object System.Text.UTF8Encoding($false)))
    } else { New-Item -ItemType File -Path $cfg | Out-Null }
    Set-OwnerOnly $cfg   # restrict BEFORE the key is written
    if ($newFile -or $Default) {
        $text = [regex]::Replace($text, '(?m)^default_model\s*=.*\r?\n?', '')
        $text = "default_model = `"$Alias`"`n" + $text
    }
    if ($text.Length -gt 0 -and -not $text.EndsWith("`n")) { $text += "`n" }
    # Kimi sends a hard-coded reasoning_effort "medium" on turn 2+ unless a thinking effort is configured; Qwen4 templates reject "medium".
    $thinkLines = @()
    if ($text -match '(?m)^\[thinking\]') { Write-Host 'note: your config already has a [thinking] section; if you ever see a reasoning_effort "medium" error, add  effort = "high"  under it.' -ForegroundColor Yellow }
    else { $thinkLines = @('', '[thinking]', 'enabled = true', 'effort = "high"') }
    $lines = @(
        $begin, '[providers.shax-ark]', 'type = "openai"', "base_url = `"$Url/v1`"", "api_key = `"$Key`"", '',
        "[models.$Alias]", 'provider = "shax-ark"', "model = `"$ModelId`"", 'display_name = "Shax (Qwen4 on Ark)"',
        "max_context_size = $Context", "max_output_size = $MaxOutput", 'capabilities = ["thinking", "image_in"]', 'support_efforts = ["low", "high", "xhigh"]', 'default_effort = "high"'
    ) + $thinkLines + @($end)
    $block = $lines -join "`n"
    # UTF-8 without BOM (a BOM can break TOML parsing; Windows PowerShell 5.1 would add one with Out-File)
    [System.IO.File]::WriteAllText($cfg, ($text + $block + "`n"), (New-Object System.Text.UTF8Encoding($false)))
    Set-OwnerOnly $cfg
    Say "Wrote $cfg (readable only by your user)"

    # 5. Optional tools: a browser and OSINT lookups. A problem here never fails the install.
    if (-not $NoTools) {
        Say 'Setting up tools (-NoTools to skip)'
        try { Add-KimiShaxTools } catch { Write-Host "    note: tools skipped: $($_.Exception.Message)" -ForegroundColor Yellow }
    }

    # 6. Validate the config without invoking any model
    $k = Get-Command kimi -ErrorAction SilentlyContinue
    if ($k) { $old = $env:KIMI_CODE_HOME; $env:KIMI_CODE_HOME = $HomeDir; try { & kimi provider list | Out-Host } catch { } finally { $env:KIMI_CODE_HOME = $old } }
    Write-Host ''
    Write-Host 'Done. Open a NEW PowerShell window, then run:   kimi' -ForegroundColor Green
    Write-Host "Pick the model with:  /model $Alias     (or:  kimi -m $Alias)"
    Write-Host "Your key is stored in $cfg (owner-only). To remove it: run uninstall.ps1 from this repo, then ask Shax to revoke your key."
    Write-Host "Note: your prompts are processed on Shax's machine."
    return $true
}

if (-not $env:SHAX_NO_AUTORUN) {
    # tiny argument parser so it works both piped to iex (no args) and as a file with -Url ... flags
    $opt = @{}; $a = @($args); $i = 0
    while ($i -lt $a.Count) {
        $n = [string]$a[$i]
        switch -Regex ($n) {
            '^-(Default|NoInstall|NoVerify|NoGit|NoTools)$' { $opt[$Matches[1]] = $true; $i++ }
            '^-(Url|Key|Alias|ModelId)$' { $opt[$Matches[1]] = [string]$a[$i + 1]; $i += 2 }
            '^-(Context|MaxOutput)$' { $opt[$Matches[1]] = [int]$a[$i + 1]; $i += 2 }
            '^-Home$' { $opt['Home_'] = [string]$a[$i + 1]; $i += 2 }
            default { Write-Host "unknown option: $n" -ForegroundColor Red; $i++ }
        }
    }
    $ok = Install-KimiShax @opt
    # never `exit` when piped to iex: that would close the user's PowerShell window
    if (-not $ok -and $MyInvocation.MyCommand.Path) { exit 1 }
}
