# Removes only the managed kimi-shax block from the Kimi config (Kimi Code and Git stay installed). ASCII only.
$HomeDir = $env:KIMI_CODE_HOME
if (-not $HomeDir) { $up = $env:USERPROFILE; if (-not $up) { $up = $env:HOME }; $HomeDir = Join-Path $up '.kimi-code' }
$cfg = Join-Path $HomeDir 'config.toml'
if (-not (Test-Path $cfg)) { Write-Host "no config at $cfg"; return }
Copy-Item $cfg ("$cfg.bak-shax-uninstall-" + (Get-Date -Format 'yyyyMMdd-HHmmss'))
$begin = '# >>> kimi-shax (managed block, re-run the installer to update) >>>'; $end = '# <<< kimi-shax <<<'
$text = [System.IO.File]::ReadAllText($cfg)
$text = [regex]::Replace($text, '(?s)' + [regex]::Escape($begin) + '.*?' + [regex]::Escape($end) + '\r?\n?', '')
$text = [regex]::Replace($text, '(?m)^default_model\s*=\s*"shax"\s*\r?\n?', '')
[System.IO.File]::WriteAllText($cfg, $text, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "removed the kimi-shax block from $cfg (backup kept next to it)"
