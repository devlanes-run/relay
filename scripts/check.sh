#!/usr/bin/env bash
# Usage: scripts/check.sh IROH_RELAY_BINARY
#
# Checks config.toml against the iroh-relay binary it is written for, without Let's Encrypt
# and without root: every key is one the relay reads, the relay starts with the config of
# each instance in instances/ (its ACME directory pointed at a closed local port), and a
# copy with a self-signed certificate serves HTTP, QUIC address discovery and metrics.
set -euo pipefail

HTTP=127.0.0.1:13340
HTTPS=127.0.0.1:13443
QUIC_PORT=17842
METRICS=127.0.0.1:19090

log() { printf '== %s\n' "$*"; }
die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

parse_args() {
  [ "$#" -eq 1 ] || die "usage: scripts/check.sh IROH_RELAY_BINARY"
  RELAY=$(realpath "$1")
  [ -x "$RELAY" ] || die "$1 is not executable"
  WORK=$(mktemp -d)
  trap 'stop_relay; rm -rf "$WORK"' EXIT
}

check_keys() {
  log "config.toml has only keys the relay reads"
  python3 scripts/relay_config.py keys config.toml
}

# Prints RELAY_HOSTNAME from an instance file.
instance_hostname() {
  sed -n 's/^RELAY_HOSTNAME=//p' "$1"
}

# Waits until $1 answers curl with the remaining arguments, or the relay exits.
wait_for() {
  local url=$1
  shift
  for _ in $(seq 50); do
    curl -fsS -o /dev/null "$@" "$url" 2>/dev/null && return 0
    kill -0 "$PID" 2>/dev/null || die "the relay exited; log: $(cat "$WORK/relay.log")"
    sleep 0.2
  done
  die "no answer from $url; log: $(cat "$WORK/relay.log")"
}

start_relay() {
  "$RELAY" "$@" >"$WORK/relay.log" 2>&1 &
  PID=$!
}

stop_relay() {
  [ -n "${PID:-}" ] || return 0
  kill "$PID" 2>/dev/null || true
  wait "$PID" 2>/dev/null || true
  PID=
}

check_metrics_and_quic() {
  wait_for "http://$METRICS/metrics"
  curl -fsS "http://$METRICS/metrics" | grep -q '^relayserver_accepts_total' ||
    die "metrics lack relayserver_accepts_total"
  ss -Huln "sport = :$QUIC_PORT" | grep -q . || die "nothing listens on UDP $QUIC_PORT"
}

# Each instance's config with Let's Encrypt's directory replaced by a closed local port, so
# the relay builds its ACME client and starts without contacting anyone.
check_instances() {
  local file hostname
  for file in instances/*.env; do
    hostname=$(instance_hostname "$file")
    [ -n "$hostname" ] || die "$file sets no RELAY_HOSTNAME"
    log "$hostname starts with Let's Encrypt"
    python3 scripts/relay_config.py local config.toml "$hostname" "$WORK" acme >"$WORK/acme.toml"
    grep -q "^hostname = \"$hostname\"$" "$WORK/acme.toml" || die "no hostname in the config"
    IROH_RELAY_ACME_URL=https://127.0.0.1:9/directory start_relay -c "$WORK/acme.toml"
    wait_for "http://$HTTP/generate_204" -H 'X-Iroh-Challenge: ts_check'
    curl -fsS -D - -o /dev/null -H 'X-Iroh-Challenge: ts_check' "http://$HTTP/generate_204" |
      grep -qi '^x-iroh-response: response ts_check' || die "captive portal check failed"
    ss -Hltn "sport = :${HTTPS##*:}" | grep -q . || die "nothing listens on $HTTPS"
    check_metrics_and_quic
    stop_relay
  done
}

# A self-signed certificate in Manual mode and --dev: plain HTTP, with QUIC address
# discovery on the certificate, so /healthz and the limits are exercised.
check_manual() {
  log "config.toml serves over HTTP with a self-signed certificate"
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 1 \
    -subj /CN=localhost -addext subjectAltName=DNS:localhost \
    -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
  python3 scripts/relay_config.py local config.toml localhost "$WORK" manual >"$WORK/manual.toml"
  start_relay --dev -c "$WORK/manual.toml"
  wait_for "http://$HTTP/healthz"
  curl -fsS "http://$HTTP/healthz" | grep -q '"status":"ok"' || die "/healthz is not ok"
  check_metrics_and_quic
  check_quic_handshake
  stop_relay
}

# OpenSSL 3.2 and later can complete the QUIC address discovery handshake.
check_quic_handshake() {
  if ! openssl s_client -help 2>&1 | grep -q -- '-quic'; then
    log "skipped the QUIC handshake: $(openssl version) has no QUIC client"
    return 0
  fi
  openssl s_client -quic -alpn /iroh-qad/0 -connect "127.0.0.1:$QUIC_PORT" \
    -servername localhost -CAfile "$WORK/cert.pem" -verify_return_error </dev/null 2>&1 |
    grep -q '^ALPN protocol: /iroh-qad/0' || die "no QUIC handshake on UDP $QUIC_PORT"
  log "QUIC address discovery handshake on UDP $QUIC_PORT"
}

main() {
  parse_args "$@"
  check_keys
  check_instances
  check_manual
  log "ok: $("$RELAY" --version)"
}

main "$@"
