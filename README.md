# kimi-shax-client

Adds a `/model shax` option to [Kimi Code](https://www.kimi.com/code/docs/) that runs on Shax's local model (Qwen4 on his Ark workstation), reached over Tailscale.
This repo contains **no personal data, no URL and no key**: you get those from Shax. It does not contain or modify the Kimi binary; it uses the official installer.

## What you need first
1. **Tailscale** installed and logged in on your PC, and added to Shax's tailnet (Shax has to invite or share with you). Check: `tailscale status`.
2. **A personal API key and the gateway URL from Shax.** His gateway gives each person their own key, allows 3 simultaneous requests per key, and does not log message bodies.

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

Options: `--alias NAME`, `--context N` (default 262144), `--no-install`, `--no-verify`, `--home DIR`, `--key KEY` (works, but a key on the command line is visible in process lists and shell history). Env: `SHAX_URL`, `SHAX_KEY`, `KIMI_CODE_HOME`.

## Safety notes
- The URL must be `https://` (plain `http://` is accepted only for localhost). The key is sent in the `Authorization` header on every request.
- The connectivity check is `GET /v1/models` only; the installer never sends a prompt. The key is passed to curl through stdin, not argv.
- Your key is stored in `~/.kimi-code/config.toml` (mode 600). Treat that file as a secret.
- Your prompts and files you send are processed on Shax's computer. Do not send anything you would not want him to be able to see.
- The model is shared with Shax's own work; if it feels slow, that is why. The context window is advertised as 262,144 tokens by default.
- Windows (native, not WSL): not provided or tested yet. Use WSL2 with Tailscale reachable from it, or ask Shax.

## Tests
`./tests/test_install.sh` uses a fake local gateway and a temp config; it sends nothing anywhere.
