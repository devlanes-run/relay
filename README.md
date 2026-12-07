<p align="center">
   <b>Using devlanes?</b> Please consider <a href="https://github.com/sponsors/arthurfiorette" target="_blank">donating</a> to support my open source work ❤️
  <br />
  <sup>
   Help devlanes grow! Star and share this amazing repository with your friends and co-workers!
  </sup>
</p>

<br />

<p align="center" title="devlanes">
  <a href="https://devlanes.run" target="_blank" rel="noopener noreferrer">
    <img src="https://devlanes.run/assets/banner.png" alt="devlanes: Run your stack anywhere. Open it on localhost." />
  </a>
</p>

<br />
<br />

# devlanes relay

> The iroh relays for devlanes' peer-to-peer connections.

<br />

The config and Compose file that run [iroh-relay](https://github.com/n0-computer/iroh/tree/v1.5.0/iroh-relay) 1.5.0, unmodified, from n0's image, at `relay1.devlanes.run` and `relay2.devlanes.run`. The relays introduce two [devlanes](https://devlanes.run/) daemons to each other so they can connect directly, and a rate limit keeps them from carrying the daemons' traffic. Every instance runs the same files; only its host name differs.

<br />

- [Read the devlanes docs.](https://devlanes.run/docs/)
- [Read the iroh relay source.](https://github.com/n0-computer/iroh/tree/v1.5.0/iroh-relay/src)

<br />

## The relay's job

Each endpoint keeps one HTTPS connection to a relay. Until two endpoints have a direct path, the relay forwards their QUIC handshake and hole punching messages, addressed by endpoint ID. It answers QUIC address discovery on UDP 7842, telling each endpoint the public IP address and port it sees for it, and a captive portal check on port 80. Once a direct path forms, data stops crossing the relay.

The relay sees which endpoint IDs (public keys) connect, from which IP address and port, when they connect and disconnect, and the sender, recipient and size of each datagram it forwards. It cannot read the datagrams: they are QUIC packets encrypted end to end between the two endpoints, with keys the relay never has.

It keeps nothing on disk except its Let's Encrypt account and certificate. Connected endpoints exist only in memory, and the metrics are counters. Logging is at the error level unless `RUST_LOG` sets another, and error lines name the client's IP address, port and a short endpoint ID; `compose.yaml` rotates the log at 3 files of 10 MB. Let's Encrypt receives the contact address and the host name.

## Rate limit

Each connection may send 16 KiB/s into the relay after a 64 KiB burst. Hole punching fits in the burst, and 16 KiB/s is too slow for real work. Throttling holds the sender back and drops nothing.

## Two relays

iroh tells whether a network changes its public port per destination, the usual reason hole punching fails, by comparing the addresses that QUIC address discovery reports from different relays. One relay cannot answer that. iroh sends one probe per relay URL, to the address the relay's host name resolves to, on UDP 7842, so the relays need different host names and different IP addresses. Two names for one address produce the same answer twice. IPv4 and IPv6 are compared separately, so each family needs two relays that answer on it.

The relays share nothing at run time and never contact each other, so one can be down without the other noticing. Each server has its own certificate, ACME account and logs. While one relay is down, clients get no port comparison.

To add a relay, deploy the same files on another server with its own host name and addresses.

## Deploy a relay

For each server, here `relay.example.org`:

1. Set up a Linux server with a public IPv4 and IPv6 address, and install Docker Engine with the Compose plugin.
2. Open inbound 80/tcp, 443/tcp and 7842/udp to everyone and SSH to your own address, and close everything else, in the provider's firewall and on the host:

   ```sh
   sudo ufw default deny incoming
   sudo ufw default allow outgoing
   sudo ufw allow from <your address> to any port 22 proto tcp
   sudo ufw allow 80/tcp
   sudo ufw allow 443/tcp
   sudo ufw allow 7842/udp
   sudo ufw enable
   ```

3. Point an A and an AAAA record for the host name at the server's addresses. The name must resolve straight to the server, not to a proxy or CDN, because a proxy carries neither UDP nor the relay's own TLS. Wait until `dig +short relay.example.org A` prints the server's address.
4. On the server:

   ```sh
   git clone https://github.com/devlanes-run/relay
   cd relay
   cp .env.example .env
   sudo cp host/60-iroh-relay.conf /etc/sysctl.d/
   sudo sysctl --system
   ```

5. Set `RELAY_HOSTNAME` in `.env` to the server's host name, and replace the placeholder `contact` in `config.toml` with the address Let's Encrypt should write to.
6. Start it:

   ```sh
   docker compose up --detach --wait
   ```

   The relay asks Let's Encrypt for its certificate as soon as it starts. `docker compose logs relay` shows errors if the request fails.

7. Run the checks below from your own machine.

Port 80 answers iroh's captive portal check; Let's Encrypt validates on 443 (TLS-ALPN-01). ufw filters the relay because the relay publishes no Docker ports. Keep the host's packages updated, for example with `unattended-upgrades` on Debian and Ubuntu, and update the image as described under "Update the relay".

## Checks

Replace `relay.example.org` with each relay's host name.

```sh
curl -fsS https://relay.example.org/healthz
# {"status":"ok","version":"1.5.0","git_hash":"unknown"}
```

`curl` succeeds only with a valid certificate for that name.

```sh
openssl s_client -quic -alpn /iroh-qad/0 -connect relay.example.org:7842 -servername relay.example.org </dev/null 2>&1 | grep -E '^(Verification|ALPN protocol)'
# Verification: OK
# ALPN protocol: /iroh-qad/0
```

This completes a QUIC handshake on UDP 7842 and needs OpenSSL 3.2 or later.

To confirm the relay sees real client addresses, keep `openssl s_client -connect relay.example.org:443` open on your machine and run `ss -Htn state established '( sport = :443 )'` on the server: the peer address must be your network's public address. For UDP, run `sudo tcpdump -ni any -c 3 udp port 7842` on the server during the QUIC command above. The relay uses the host's sockets, so these are the addresses it reports.

Run the `curl` and `openssl` commands for both names from the same machine to check that it reaches both relays. On each server, `docker compose ps` shows the relay as healthy.

## Container

`compose.yaml` runs the relay as UID 65532 with every capability dropped, `no-new-privileges`, Docker's default seccomp and AppArmor profiles, a read-only root filesystem with a 1 MB `/tmp`, the config mounted read-only, and limits for memory, CPU, processes and open files. A one-shot `certs-owner` service gives the certificate volume to UID 65532 and exits. The host's `net.ipv4.ip_unprivileged_port_start=80` lets the relay bind 80 and 443 without `NET_BIND_SERVICE`.

The relay uses the host's network stack. QUIC address discovery reports the source address of each packet, and Docker's published ports can replace that address: on an IPv4-only bridge, Docker's userland proxy forwards IPv6 connections to the container's IPv4 address, so the relay would see a Docker address. Host networking removes Docker from the path for both families. Metrics listen on the server's `127.0.0.1:9090` only.

## Metrics

```sh
curl -s http://127.0.0.1:9090/metrics | grep -v '^#'
```

| Metric | Meaning |
| --- | --- |
| `relayserver_accepts_total`, `relayserver_disconnects_total` | Relay connections accepted and closed. The difference is the number connected now. |
| `relayserver_unique_client_keys_total` | Distinct endpoint IDs, counted per day. |
| `relayserver_bytes_recv_total`, `relayserver_bytes_sent_total` | Bytes of datagrams received from and sent to endpoints. |
| `relayserver_conns_rx_ratelimited_total`, `relayserver_bytes_rx_ratelimited_total` | Connections that hit the rate limit, and the bytes it held back. A steady rise means someone is sending data through the relay. |
| `relayserver_send_packets_dropped_total` | Datagrams dropped because the recipient was not connected or writing to it failed. |
| `relayserver_qad_connections_total`, `relayserver_qad_incoming_error_total` | QUIC address discovery connections, and handshakes that failed. |

## Self-host a relay

Copy this repository and deploy each relay as above. Point devlanes at your relays with the `remote.relays` setting, a list of relay URLs such as `https://relay1.example.org`. For devlanes to tell whether a network changes ports per destination, list two relays on different IP addresses.

## Update the relay

The relay's version follows the iroh version devlanes pins. The iroh version workflow compares `compose.yaml` with `iroh-relay` in devlanes' `Cargo.lock` on every pull request and once a day, and fails once they differ.

1. Find the tag `vX.Y.Z` on [Docker Hub](https://hub.docker.com/r/n0computer/iroh-relay/tags) and its index digest, and set both in `compose.yaml` for both services.
2. Read `iroh-relay/src/main.rs` at that tag, update the key list in `scripts/relay_config.py`, and update the version in this README.
3. Push. CI copies the relay out of the new image and runs the config and the container against it.
4. On each server: `git pull && docker compose up --detach --wait`.

An endpoint and a relay of different versions agree on a relay protocol version when the connection opens. 1.5.0 speaks `iroh-relay-v2` and `iroh-relay-v1` and refuses a client that offers neither. Config keys can change between versions, which step 2 catches.

## License

Licensed under the **Apache-2.0 License**. See [`LICENSE`](https://github.com/devlanes-run/relay/blob/main/LICENSE) for more information.
