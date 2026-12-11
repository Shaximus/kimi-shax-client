# kimi-shax-client

Adds a `/model shax` option to [Kimi Code](https://www.kimi.com/code/docs/) that runs on Shax's local model (Qwen4 on his Ark workstation), reached over Tailscale.
This repo contains **no personal data, no URL and no key**: you get those from Shax. It does not contain or modify the Kimi binary; it uses the official installer.

## What you need first
1. **Tailscale** installed and logged in on your PC, and added to Shax's tailnet (Shax has to invite or share with you). Check: `tailscale status`.
2. **A personal API key and the gateway URL from Shax.** His gateway gives each person their own key, allows 3 simultaneous requests per key, and does not log message bodies.

## Install on Windows 10/11 (PowerShell)
1. Install **Tailscale** for Windows (https://tailscale.com/download/windows), sign in, and accept Shax's invite so you are on his tailnet. Check that the tray icon says Connected.
2. Open **PowerShell** (normal window, not admin) and paste, filling in what Shax sent you:
```powershell
$env:SHAX_URL = 'https://<URL-FROM-SHAX>'
$env:SHAX_KEY = '<YOUR-KEY>'     # or skip this line and you will be asked (hidden input)
irm https://raw.githubusercontent.com/Shaximus/kimi-shax-client/main/install.ps1 | iex
```
It installs **Git for Windows** (needed by Kimi Code; via winget, a permission prompt may appear) and the official **Kimi Code CLI** if missing, checks the connection, writes your config, and adds the tools below.
3. Close PowerShell, open a **new** one, and run `kimi`, then `/model shax`.

If `irm | iex` is blocked, save `install.ps1` from this repo and run `powershell -ExecutionPolicy Bypass -File install.ps1 -Url https://<URL-FROM-SHAX>`. Remove with `uninstall.ps1`. Flags: `-Key`, `-Alias`, `-Context`, `-Default`, `-NoInstall`, `-NoVerify`, `-NoTools`, `-NoGit`, `-Home`.

**Windows status:** the model connection has been installed and used on a real Windows PC. The automatic tool setup is newer and has only been tested with PowerShell on Linux; if a tool fails, the rest still works, and `-NoTools` skips it.

## Install (Linux, macOS, WSL)
```bash
export SHAX_KEY='<YOUR-KEY>'     # keeps the key out of process lists; or omit it and you will be asked (hidden input)
curl -fsSL https://raw.githubusercontent.com/Shaximus/kimi-shax-client/main/install.sh | bash -s -- --url <URL-FROM-SHAX>
```
Then:
```bash
kimi
/model shax        # or: kimi -m shax
```
If you do not already have a Kimi config, `shax` becomes your default model. If you do, your config is backed up (`config.toml.bak-shax-<time>`), your own settings are untouched, and `--default` makes `shax` the default.
Re-running the installer updates the managed block; `uninstall.sh` removes it.

Options: `--alias NAME`, `--context N` (default 1048576, the server's full 1M context), `--no-install`, `--no-verify`, `--no-tools`, `--home DIR`, `--key KEY` (works, but a key on the command line is visible in process lists and shell history). Env: `SHAX_URL`, `SHAX_KEY`, `SHAX_CONTEXT`, `KIMI_CODE_HOME`.

## Tools it adds
| Tool | What it does | Needs |
|---|---|---|
| Browser ([chrome-devtools-mcp](https://github.com/ChromeDevTools/chrome-devtools-mcp)) | Kimi can open and use web pages, in its own clean Chrome that is not logged in to your accounts | Google Chrome, Node.js 22.12+ |
| OSINT ([OpenOSINT](https://github.com/OpenOSINT/OpenOSINT)) | Passive lookups on domains, IPs and companies | [uv](https://docs.astral.sh/uv/) |

On Windows the installer gets Node.js and uv through winget. On Linux and macOS it uses them if they are there and tells you if not. They run on your PC, in `~/.kimi-code/mcp.json`; tools you already have are kept, and the uninstaller removes only what it added. Images work too: just attach one.

## Safety notes
- The URL must be `https://` (plain `http://` is accepted only for localhost). The key is sent in the `Authorization` header on every request.
- The connectivity check is `GET /v1/models` only; the installer never sends a prompt. The key is passed to curl through stdin, not argv.
- Your key is stored in `~/.kimi-code/config.toml` (mode 600). Treat that file as a secret.
- Your prompts and files you send are processed on Shax's computer. Do not send anything you would not want him to be able to see.
- The model is shared with Shax's own work; if it feels slow, that is why. The context window is advertised as 1,048,576 tokens by default; one very long session uses a large share of the model's memory, so other people's sessions may slow down.

## Tests
`./tests/test_install.sh` (bash) and `pwsh tests/test_install.ps1` (PowerShell) use a fake local gateway and a temp config; they send nothing anywhere.
