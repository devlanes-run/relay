# Working in this repository

This repository runs n0's unmodified `iroh-relay` for devlanes at `relay1.devlanes.run` and `relay2.devlanes.run`. It holds no code that runs on the servers: `config.toml` is shared by every instance, `instances/<name>.env` sets each instance's `RELAY_HOSTNAME`, `compose.yaml` runs the pinned image, and `host/` holds the one host setting the container needs. `HETZNER.md` is the only provider-specific file.

## Layout

```text
config.toml               relay config for every instance; @RELAY_HOSTNAME@ is filled in at start
instances/<name>.env      RELAY_HOSTNAME for one server, copied to .env there
compose.yaml              the relay and the one-shot certs-owner service
host/60-iroh-relay.conf   sysctl that lets the relay bind 80 and 443 without capabilities
scripts/check.sh          runs config.toml against an iroh-relay binary
scripts/check-container.sh checks a running compose.yaml on the host
scripts/relay_config.py   key list from iroh-relay's main.rs, and local config variants
HETZNER.md                Hetzner Cloud locations, servers and firewall
```

## Changing the config

- The relay ignores keys it does not know, without a warning. Every key must be a field of `Config`, `TlsConfig`, `Limits`, `PerClientRateLimitConfig` or `RateLimitConfig` in `iroh-relay/src/main.rs` at the pinned tag, with that name and type. Read the source; never write a key from memory or from blog posts.
- When the source and iroh's documentation disagree, the source at the pinned tag wins.
- Each setting has a comment that says why it has its value.
- Never add a per-instance copy of the config. Only what must differ per server goes in `instances/<name>.env`.
- The relay version equals the iroh version devlanes pins. Change the tag and the digest together, in both services of `compose.yaml`, and update the key list in `scripts/relay_config.py`.
- Keep the restrictions in `compose.yaml`: no capabilities on the relay, `no-new-privileges`, a fixed numeric UID, a read-only root, host networking (QUIC address discovery must see real client addresses) and metrics on `127.0.0.1` only.

## Validating

```sh
scripts/check.sh /path/to/iroh-relay   # Linux; the musl binary from the iroh release for the pinned tag
```

It needs `python3` 3.11 or later, `curl`, `ss` and `openssl`, and binds 127.0.0.1 ports 13340, 13443, 17842 and 19090. CI runs it against the binary copied out of the pinned image, then starts `compose.yaml` on the runner and runs `scripts/check-container.sh`, and runs actionlint, shellcheck and Vale. Say in your summary which checks ran and which did not.

## Public content

The repository is public. Never commit e-mail addresses, IP addresses, certificates, keys, `.env` files or paths from your machine. `contact` stays a placeholder here; the operator sets it on the server.

## Commits

- Never force push `main`.
- Commit messages and pull request titles are imperative sentences without a type prefix: `Add the relay3 instance`, not `feat: add relay3`.
- A pull request opened by an AI agent names the agent and model in its description (for example `Claude Code / Claude Opus 4.1`).

## Writing

READMEs and comments follow the writing rules of devlanes-run/devlanes: lead with the point, plain words, sentence-case headings, no headings starting with What, Why, Where or How, no em dashes, no bold-first bullets, no marketing words, no rhetorical questions, no counting items before listing them. A comment says why a value is what it is, never what the line already says. Vale checks the Markdown files with the rules in `.vale.ini`.
