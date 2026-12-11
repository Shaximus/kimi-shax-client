# Removes the managed kimi-shax block (and your key) from the Kimi config. Kimi Code and Git stay installed. ASCII only.
$isWin = ([System.Environment]::OSVersion.Platform -eq 'Win32NT')
function Set-OwnerOnly([string]$Path) {
    try {
        if ($isWin) { $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value; & icacls $Path /inheritance:r /grant:r "*${sid}:(R,W)" | Out-Null; if ($LASTEXITCODE -ne 0) { throw "icacls exit code $LASTEXITCODE" } }
        elseif (Get-Command chmod -ErrorAction SilentlyContinue) { & chmod 600 $Path }
    } catch { Write-Host "warning: could not restrict permissions on $Path ($($_.Exception.Message))." -ForegroundColor Yellow }
}
$HomeDir = $env:KIMI_CODE_HOME
if (-not $HomeDir) { $up = $env:USERPROFILE; if (-not $up) { $up = $env:HOME }; $HomeDir = Join-Path $up '.kimi-code' }
$cfg = Join-Path $HomeDir 'config.toml'
# tools this installer added (listed in kimi-shax-tools.json); yours are kept
$mark = Join-Path $HomeDir 'kimi-shax-tools.json'; $mcp = Join-Path $HomeDir 'mcp.json'
if (Test-Path $mark) {
    try {
        $names = @([System.IO.File]::ReadAllText($mark) | ConvertFrom-Json | ForEach-Object { $_ })
        if (Test-Path $mcp) {
            $data = [System.IO.File]::ReadAllText($mcp) | ConvertFrom-Json
            foreach ($n in $names) { if ($data.mcpServers) { $data.mcpServers.PSObject.Properties.Remove($n) } }
            [System.IO.File]::WriteAllText($mcp, ($data | ConvertTo-Json -Depth 32), (New-Object System.Text.UTF8Encoding($false)))
        }
        Remove-Item $mark; Write-Host "removed tools: $($names -join ', ')"
    } catch { Write-Host "warning: could not remove the tools from mcp.json ($($_.Exception.Message))" -ForegroundColor Yellow }
}
if (-not (Test-Path $cfg)) { Write-Host "no config at $cfg"; return }
$begin = '# >>> kimi-shax (managed block, re-run the installer to update) >>>'; $end = '# <<< kimi-shax <<<'
function Strip-Key([string]$t) {
    $t = [regex]::Replace($t, '(?s)' + [regex]::Escape($begin) + '.*?' + [regex]::Escape($end) + '\r?\n?', '')
    return [regex]::Replace($t, '(?m)^default_model\s*=\s*"shax"\s*\r?\n?', '')
}
$utf8 = New-Object System.Text.UTF8Encoding($false)
$text = Strip-Key ([System.IO.File]::ReadAllText($cfg))
if ($text -match '(?m)^\[providers\.shax-ark\]') { Write-Host "error: a [providers.shax-ark] section is still present outside the managed markers (hand-edited?). Nothing was changed. Delete that section by hand, then re-run." -ForegroundColor Red; return }
$bak = "$cfg.bak-shax-uninstall-" + (Get-Date -Format 'yyyyMMdd-HHmmss')
New-Item -ItemType File -Path $bak | Out-Null; Set-OwnerOnly $bak
[System.IO.File]::WriteAllText($bak, $text, $utf8)
[System.IO.File]::WriteAllText($cfg, $text, $utf8)
$n = 0; $bad = 0
foreach ($f in (Get-ChildItem -Path $HomeDir -Filter 'config.toml.bak-shax-*' -ErrorAction SilentlyContinue)) {
    $t2 = Strip-Key ([System.IO.File]::ReadAllText($f.FullName))
    if ($t2 -match '(?m)^\[providers\.shax-ark\]') { Write-Host "warning: could not clean $($f.FullName) (hand-edited?); delete it yourself" -ForegroundColor Yellow; $bad++ }
    else { Set-OwnerOnly $f.FullName; [System.IO.File]::WriteAllText($f.FullName, $t2, $utf8); $n++ }
}
Write-Host "removed the kimi-shax block and your key from $cfg; key-free backup: $bak; scrubbed $n older backup(s)."
if ($bad -gt 0) { return }
Write-Host "Ask Shax to revoke your key."
