# Run with: pwsh tests/test_install.ps1   (fake local gateway + temp config; sends nothing anywhere, no model is invoked)
$ErrorActionPreference = 'Stop'
$env:SHAX_NO_TOOLS = '1'
$root = Split-Path -Parent $PSScriptRoot
$env:SHAX_NO_AUTORUN = '1'; . (Join-Path $root 'install.ps1'); Remove-Item Env:SHAX_NO_AUTORUN
$T = Join-Path ([IO.Path]::GetTempPath()) ("kimishax-" + [guid]::NewGuid().ToString('N')); New-Item -ItemType Directory $T | Out-Null
$port = Get-Random -Minimum 21000 -Maximum 29000
@'
import http.server, sys
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(s):
        ok = s.headers.get('Authorization') == 'Bearer testkey-123'
        s.send_response(200 if (s.path == '/v1/models' and ok) else 401); s.end_headers(); s.wfile.write(b'{}')
    def log_message(*a): pass
http.server.HTTPServer(('127.0.0.1', int(sys.argv[1])), H).serve_forever()
'@ | Set-Content (Join-Path $T 'stub.py')
$py = if (Get-Command python3 -ErrorAction SilentlyContinue) { 'python3' } else { 'python' }
$sp = @{ FilePath = $py; ArgumentList = @((Join-Path $T 'stub.py'), $port); PassThru = $true }
if ($PSVersionTable.PSEdition -eq 'Desktop' -or $IsWindows) { $sp['WindowStyle'] = 'Hidden' }
$srv = Start-Process @sp; Start-Sleep -Milliseconds 800
$fails = 0; function Check($name, $cond) { if ($cond) { Write-Host "ok   $name" } else { Write-Host "FAIL $name" -ForegroundColor Red; $script:fails++ } }
try {
    $u = "http://127.0.0.1:$port"; $h1 = Join-Path $T 'home1'; $cfg = Join-Path $h1 'config.toml'
    $r = Install-KimiShax -Url $u -Key 'testkey-123' -NoInstall -Home_ $h1 6>$null
    Check 'fresh install returns $true' ($r -eq $true)
    $txt = [IO.File]::ReadAllText($cfg); $bytes = [IO.File]::ReadAllBytes($cfg)
    Check 'default_model set' ($txt -match 'default_model = "shax"')
    Check 'model block present' ($txt -match '(?m)^\[models\.shax\]')
    Check 'default_effort high set (Qwen4 rejects medium)' ($txt -match 'default_effort = "high"')
    Check '[thinking] effort high written when absent' (($txt -match '(?m)^\[thinking\]') -and ($txt -match 'effort = "high"'))
    Check 'no UTF-8 BOM' (-not ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB))
    Check 'base_url ends with /v1' ($txt -match 'base_url = "http://127\.0\.0\.1:\d+/v1"')
    $r = Install-KimiShax -Url $u -Key 'testkey-123' -NoInstall -Home_ $h1 6>$null
    $txt = [IO.File]::ReadAllText($cfg); Check 're-run is idempotent (one block)' (([regex]::Matches($txt, '(?m)^\[models\.shax\]')).Count -eq 1)
    $before = (Get-FileHash $cfg).Hash
    $r = Install-KimiShax -Url $u -Key 'wrong' -NoInstall -Home_ $h1 6>$null 2>$null
    Check 'wrong key refused' ($r -eq $false); Check 'config untouched on failure' ((Get-FileHash $cfg).Hash -eq $before)
    $r = Install-KimiShax -Url 'http://127.0.0.1:9' -Key 'testkey-123' -NoInstall -Home_ $h1 6>$null 2>$null
    Check 'unreachable gateway refused' ($r -eq $false)
    $r = Install-KimiShax -Url 'http://example.com' -Key 'k' -NoInstall -NoVerify -Home_ $h1 6>$null 2>$null
    Check 'plain http to remote host refused' ($r -eq $false)
    $r = Install-KimiShax -Url 'https://u:p@example.com' -Key 'k' -NoInstall -NoVerify -Home_ $h1 6>$null 2>$null
    Check 'userinfo URL refused' ($r -eq $false)
    $h2 = Join-Path $T 'home2'; New-Item -ItemType Directory $h2 | Out-Null
    [IO.File]::WriteAllText((Join-Path $h2 'config.toml'), "default_model = `"mine`"`n[providers.mine]`ntype = `"openai`"`nbase_url = `"http://x/v1`"`napi_key = `"k`"`n")
    $r = Install-KimiShax -Url $u -Key 'testkey-123' -NoInstall -Home_ $h2 6>$null
    $t2 = [IO.File]::ReadAllText((Join-Path $h2 'config.toml'))
    Check 'existing default model kept' ($t2 -match 'default_model = "mine"'); Check 'existing provider kept' ($t2 -match '\[providers\.mine\]')
    Check 'backup written' ((Get-ChildItem $h2 -Filter 'config.toml.bak-shax-*').Count -ge 1)
    $r = Install-KimiShax -Url $u -Key 'testkey-123' -NoInstall -Default -Home_ $h2 6>$null
    $t2 = [IO.File]::ReadAllText((Join-Path $h2 'config.toml')); Check '-Default switches default to shax' (($t2 -match 'default_model = "shax"') -and ($t2 -notmatch 'default_model = "mine"'))
    $h7 = Join-Path $T 'home7'; New-Item -ItemType Directory $h7 | Out-Null; [IO.File]::WriteAllText((Join-Path $h7 'config.toml'), "[thinking]`nenabled = true`n")
    $null = Install-KimiShax -Url $u -Key 'testkey-123' -NoInstall -Home_ $h7 6>$null 3>$null
    Check 'existing [thinking] section not duplicated' (([regex]::Matches([IO.File]::ReadAllText((Join-Path $h7 'config.toml')), '(?m)^\[thinking\]')).Count -eq 1)
    # uninstall scrubs older backups and tolerates CRLF; refuses hand-edited leftovers
    $h4 = Join-Path $T 'home4'; $null = Install-KimiShax -Url $u -Key 'testkey-123' -NoInstall -Home_ $h4 6>$null
    Copy-Item (Join-Path $h4 'config.toml') (Join-Path $h4 'config.toml.bak-shax-old')
    [IO.File]::WriteAllText((Join-Path $h4 'config.toml'), ([IO.File]::ReadAllText((Join-Path $h4 'config.toml')) -replace "`n", "`r`n"))
    $env:KIMI_CODE_HOME = $h4; & (Join-Path $root 'uninstall.ps1') 6>$null | Out-Null; Remove-Item Env:KIMI_CODE_HOME
    $left = (Get-ChildItem $h4 | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join ''
    Check 'uninstall leaves no key in config or backups (CRLF)' ($left -notmatch 'testkey-123')
    $h5 = Join-Path $T 'home5'; New-Item -ItemType Directory $h5 | Out-Null; [IO.File]::WriteAllText((Join-Path $h5 'config.toml'), "[providers.shax-ark]`ntype = `"openai`"`napi_key = `"leftover`"`n")
    $r = Install-KimiShax -Url $u -Key 'testkey-123' -NoInstall -Home_ $h5 6>$null 2>$null
    Check 'install refuses a hand-edited shax-ark section' ($r -eq $false)
    # tools (fake node/npx/uv/chrome; Linux test host)
    if (-not $IsWindows) {
        $tb = Join-Path $T 'tbin'; $ub = Join-Path $T 'uvbin'; New-Item -ItemType Directory $tb, $ub | Out-Null
        Set-Content (Join-Path $tb 'node') "#!/bin/sh`necho v22.20.0"; Set-Content (Join-Path $tb 'npm') @'
#!/bin/sh
while [ $# -gt 0 ]; do [ "$1" = --prefix ] && p=$2; shift; done
d="$p/node_modules/chrome-devtools-mcp/out/Default/gen/src/bin"; mkdir -p "$d"; : > "$d/chrome-devtools-mcp.js"
'@
        foreach ($n in 'google-chrome') { Set-Content (Join-Path $tb $n) "#!/bin/sh`nexit 0" }
        Set-Content (Join-Path $ub 'openosint-mcp') "#!/bin/sh`nexit 0"; Set-Content (Join-Path $tb 'uv') "#!/bin/sh`n[ `"`$2`" = dir ] && echo $ub`nexit 0"
        & chmod -R +x $tb $ub; $oldPath = $env:PATH; $env:PATH = "${tb}:$oldPath"; Remove-Item Env:SHAX_NO_TOOLS
        $h8 = Join-Path $T 'home8'; New-Item -ItemType Directory $h8 | Out-Null; $mj = Join-Path $h8 'mcp.json'
        [IO.File]::WriteAllText($mj, '{"mcpServers":{"mine":{"command":"x","args":["one"]},"openosint":{"command":"my-own"}}}')
        $r = Install-KimiShax -Url $u -Key 'testkey-123' -NoInstall -Home_ $h8 6>$null
        $r2 = Install-KimiShax -Url $u -Key 'testkey-123' -NoInstall -Home_ $h8 6>$null
        $raw = [IO.File]::ReadAllText($mj); $m = ($raw | ConvertFrom-Json).mcpServers
        Check 'tools install returns $true' (($r -eq $true) -and ($r2 -eq $true))
        Check 'browser tool added by absolute path' ($m.'chrome-devtools'.command -eq (Join-Path $tb 'node') -and (Test-Path $m.'chrome-devtools'.args[0]) -and $m.'chrome-devtools'.args[0].StartsWith($h8))
        Check 'user tools kept, arrays intact' ($m.openosint.command -eq 'my-own' -and $m.mine.command -eq 'x' -and $raw -match '"one"\s*\]')
        Check 'mcp.json has no BOM' ([IO.File]::ReadAllBytes($mj)[0] -ne 0xEF)
        $env:KIMI_CODE_HOME = $h8; & (Join-Path $root 'uninstall.ps1') 6>$null | Out-Null; Remove-Item Env:KIMI_CODE_HOME
        $m = ([IO.File]::ReadAllText($mj) | ConvertFrom-Json).mcpServers
        Check 'uninstall removes only our tools' ((($m.PSObject.Properties.Name | Sort-Object) -join ',') -eq 'mine,openosint')
        $h9 = Join-Path $T 'home9'; New-Item -ItemType Directory $h9 | Out-Null; [IO.File]::WriteAllText((Join-Path $h9 'mcp.json'), '{broken')
        $r = Install-KimiShax -Url $u -Key 'testkey-123' -NoInstall -Home_ $h9 6>$null
        Check 'broken mcp.json left alone, install still succeeds' (($r -eq $true) -and ([IO.File]::ReadAllText((Join-Path $h9 'mcp.json')) -eq '{broken'))
        $h10 = Join-Path $T 'home10'; $r = Install-KimiShax -Url $u -Key 'testkey-123' -NoInstall -Home_ $h10 6>$null
        Check 'openosint args is an empty array' ([IO.File]::ReadAllText((Join-Path $h10 'mcp.json')) -match '"args":\s*\[\s*\]')
        $env:PATH = $oldPath; $env:SHAX_NO_TOOLS = '1'
    }
    if (Get-Command kimi -ErrorAction SilentlyContinue) {
        $env:KIMI_CODE_HOME = $h1; $o = (& kimi provider list 2>&1 | Out-String); Remove-Item Env:KIMI_CODE_HOME
        Check 'real kimi parses the config' ($o -match 'shax-ark')
    }
} finally { Stop-Process -Id $srv.Id -ErrorAction SilentlyContinue; Remove-Item -Recurse -Force $T -ErrorAction SilentlyContinue }
if ($fails -eq 0) { Write-Host 'all Windows installer tests passed' -ForegroundColor Green } else { Write-Host "$fails test(s) failed" -ForegroundColor Red; exit 1 }
