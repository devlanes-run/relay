"""Checks config.toml and writes the variants scripts/check.sh runs.

Usage:
  relay_config.py keys CONFIG
      Refuses keys iroh-relay 1.5.0 does not read.
  relay_config.py local CONFIG HOSTNAME DIR (acme | manual) [HOST]
      Prints CONFIG with HOSTNAME in place of @RELAY_HOSTNAME@, every socket on HOST
      (default 127.0.0.1) and a high port, and cert_dir in DIR. `manual` swaps Let's Encrypt
      for DIR/cert.pem and DIR/key.pem.
"""

import re
import sys
import tomllib

# The fields of Config, TlsConfig, Limits, PerClientRateLimitConfig and RateLimitConfig in
# iroh-relay-1.5.0/src/main.rs. The relay ignores any other key without a warning.
KEYS = {
    (): {
        "enable_relay",
        "http_bind_addr",
        "tls",
        "enable_quic_addr_discovery",
        "limits",
        "enable_metrics",
        "metrics_bind_addr",
        "key_cache_capacity",
        "access",
    },
    ("tls",): {
        "https_bind_addr",
        "quic_bind_addr",
        "hostname",
        "cert_mode",
        "cert_dir",
        "manual_cert_path",
        "manual_key_path",
        "prod_tls",
        "contact",
        "dangerous_http_only",
    },
    ("limits",): {"accept_conn_limit", "accept_conn_burst", "client"},
    ("limits", "client"): {"rx"},
    ("limits", "client", "rx"): {"bytes_per_second", "max_burst_bytes"},
}

LOCAL_PORTS = {
    "http_bind_addr": 13340,
    "https_bind_addr": 13443,
    "quic_bind_addr": 17842,
    "metrics_bind_addr": 19090,
}


def unknown_keys(table: dict, path: tuple = ()) -> list[str]:
    """Returns the dotted names of keys the relay would ignore."""
    found = []
    for key, value in table.items():
        name = ".".join(path + (key,))
        if key not in KEYS[path]:
            found.append(name)
        elif isinstance(value, dict) and path + (key,) in KEYS:
            found += unknown_keys(value, path + (key,))
    return found


def check_keys(path: str) -> int:
    """Prints every key the relay would ignore and returns the exit code."""
    with open(path, "rb") as f:
        found = unknown_keys(tomllib.load(f))
    for key in found:
        print(f"{path}: unknown key {key}", file=sys.stderr)
    return 1 if found else 0


def local(path: str, hostname: str, directory: str, mode: str, host: str) -> int:
    """Prints the config rewritten for a local run."""
    text = open(path, encoding="utf-8").read().replace("@RELAY_HOSTNAME@", hostname)
    for key, port in LOCAL_PORTS.items():
        bind = f"[{host}]:{port}" if ":" in host else f"{host}:{port}"
        text = re.sub(rf'^{key} = ".*"$', f'{key} = "{bind}"', text, flags=re.M)
    text = re.sub(r'^cert_dir = ".*"$', f'cert_dir = "{directory}/certs"', text, flags=re.M)
    if mode == "manual":
        text = re.sub(
            r'^cert_mode = ".*"$',
            f'cert_mode = "Manual"\nmanual_cert_path = "{directory}/cert.pem"\n'
            f'manual_key_path = "{directory}/key.pem"',
            text,
            flags=re.M,
        )
    print(text, end="")
    return 0


def main(args: list[str]) -> int:
    if len(args) == 2 and args[0] == "keys":
        return check_keys(args[1])
    if len(args) in (5, 6) and args[0] == "local" and args[4] in ("acme", "manual"):
        host = args[5] if len(args) == 6 else "127.0.0.1"
        return local(args[1], args[2], args[3], args[4], host)
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
