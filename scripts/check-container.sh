#!/usr/bin/env bash
# Usage: scripts/check-container.sh
#
# Checks the relay that `docker compose up` started from this folder: the restrictions in
# compose.yaml hold on the running process, the relay answers on 80, 443, 7842/udp and
# 127.0.0.1:9090 only, and the certificate volume is writable.
set -euo pipefail

log() { printf '== %s\n' "$*"; }
die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

# Prints the value of field $1 in /proc/$PID/status.
status_field() {
  awk -v k="$1:" '$1 == k { $1 = ""; sub(/^ /, ""); print }' "/proc/$PID/status"
}

expect() {
  [ "$2" = "$3" ] || die "$1 is '$2', expected '$3'"
  log "$1: $2"
}

find_relay() {
  ID=$(docker compose ps -q relay)
  [ -n "$ID" ] || die "the relay container is not running"
  PID=$(docker inspect -f '{{.State.Pid}}' "$ID")
}

check_process() {
  expect "health" "$(docker inspect -f '{{.State.Health.Status}}' "$ID")" healthy
  expect "uid" "$(status_field Uid | awk '{ print $1 }')" 65532
  expect "gid" "$(status_field Gid | awk '{ print $1 }')" 65532
  expect "effective capabilities" "$(status_field CapEff)" 0000000000000000
  expect "bounding capabilities" "$(status_field CapBnd)" 0000000000000000
  expect "no_new_privs" "$(status_field NoNewPrivs)" 1
  expect "seccomp mode (2 is a filter)" "$(status_field Seccomp)" 2
  if [ -r "/proc/$PID/attr/current" ]; then
    log "AppArmor: $(tr -d '\0' <"/proc/$PID/attr/current")"
  fi
  expect "open files limit" "$(awk '/^Max open files/ { print $4 }' "/proc/$PID/limits")" 16384
}

check_container() {
  local f='{{.HostConfig.ReadonlyRootfs}} {{.HostConfig.Privileged}} {{.HostConfig.PidMode}}'
  f+=' {{.HostConfig.IpcMode}} {{.HostConfig.NetworkMode}}'
  f+=' {{if .HostConfig.Devices}}devices{{else}}no-devices{{end}}'
  f+=' {{.HostConfig.Memory}} {{.HostConfig.NanoCpus}} {{.HostConfig.PidsLimit}}'
  expect "read-only privileged pid ipc network devices memory cpus pids" \
    "$(docker inspect -f "$f" "$ID")" "true false  private host no-devices 671088640 900000000 256"
  docker inspect -f '{{range .Mounts}}{{.Source}} {{end}}' "$ID" | grep -q docker.sock &&
    die "the Docker socket is mounted"
  docker compose exec -T relay sh -c 'touch /probe 2>/dev/null' &&
    die "the root filesystem is writable"
  log "root filesystem refuses writes"
  local hostname
  hostname=$(sed -n 's/^RELAY_HOSTNAME=//p' .env)
  docker compose exec -T relay grep -qx "hostname = \"$hostname\"" /tmp/config.toml ||
    die "the running config does not name $hostname"
  log "running config names $hostname"
  docker compose exec -T relay ls -ln /var/lib/iroh-relay/certs | grep -q ' 65532 .*cached_account_' ||
    die "no ACME account file owned by 65532 in the certificate volume"
  log "certificate volume written by 65532"
}

check_ports() {
  curl -fsS -D - -o /dev/null -H 'X-Iroh-Challenge: ts_check' http://127.0.0.1/generate_204 |
    grep -qi '^x-iroh-response: response ts_check' || die "no captive portal answer on port 80"
  ss -Hltn 'sport = :443' | grep -q . || die "nothing listens on 443/tcp"
  ss -Huln 'sport = :7842' | grep -q . || die "nothing listens on 7842/udp"
  ss -Hltn 'sport = :9090' | awk '{ print $4 }' | grep -qx '127.0.0.1:9090' ||
    die "metrics are not on 127.0.0.1:9090 only"
  curl -fsS http://127.0.0.1:9090/metrics | grep -q '^relayserver_accepts_total' ||
    die "no relay metrics"
  log "80/tcp, 443/tcp, 7842/udp and 127.0.0.1:9090 answer"
}

main() {
  find_relay
  check_process
  check_container
  check_ports
  log ok
}

main "$@"
