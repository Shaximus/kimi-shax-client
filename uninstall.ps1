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
if (-not (Test-Path $cfg)) { Write-Host "no config at $cfg"; return }
$begin = '# >>> kimi-shax (managed block, re-run the installer to update) >>>'; $end = '# <<< kimi-shax <<<'
$text = [System.IO.File]::ReadAllText($cfg)
$text = [regex]::Replace($text, '(?s)' + [regex]::Escape($begin) + '.*?' + [regex]::Escape($end) + '\r?\n?', '')
$text = [regex]::Replace($text, '(?m)^default_model\s*=\s*"shax"\s*\r?\n?', '')
# the backup is taken AFTER removing the key, so no copy of it is left behind
$bak = "$cfg.bak-shax-uninstall-" + (Get-Date -Format 'yyyyMMdd-HHmmss')
New-Item -ItemType File -Path $bak | Out-Null; Set-OwnerOnly $bak
[System.IO.File]::WriteAllText($bak, $text, (New-Object System.Text.UTF8Encoding($false)))
[System.IO.File]::WriteAllText($cfg, $text, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "removed the kimi-shax block and your key from $cfg (key-free backup: $bak)."
Write-Host "Older backups named config.toml.bak-shax-* never contain the key; delete them if you like. Ask Shax to revoke your key."
