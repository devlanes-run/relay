# Hosting on Hetzner Cloud

`relay1.devlanes.run` and `relay2.devlanes.run` run on Hetzner Cloud servers. Everything Hetzner-specific is in this file; the README's steps apply on any host. Checked against Hetzner's documentation on 2026-11-28.

## Locations

Hetzner Cloud has six [locations](https://docs.hetzner.com/cloud/general/locations/): Falkenstein (`fsn1`), Nuremberg (`nbg1`) and Helsinki (`hel1`) in Europe, Ashburn, Virginia (`ash`), Hillsboro, Oregon (`hil`), and Singapore (`sin`). It has none in South America. Ashburn, Hillsboro and Singapore offer only the AMD server plans.

Put `relay1` in Ashburn and `relay2` in Nuremberg or Falkenstein. By distance, Ashburn is the nearest Hetzner location to Brazil and to most of North America, and a German location serves Europe and puts the second relay on another continent and another network. Each client makes the relay with the lowest latency its home relay. The relay only affects how fast a connection starts: once the two daemons have a direct path, their traffic does not pass through any relay.

## Create a server

In the Hetzner Console, or with the [hcloud CLI](https://github.com/hetznercloud/cli):

```sh
hcloud server create --name relay1 --location ash --image ubuntu-24.04 \
  --type <type> --ssh-key <your key> --firewall relay
```

Pick the smallest plan the location offers; `compose.yaml`'s limits are sized for 1 vCPU and 1 GB. Keep both public addresses: a server gets a public IPv4 address and an IPv6 /64 network, of which the first address is assigned to it ([servers FAQ](https://docs.hetzner.com/cloud/servers/faq/)). Then follow the README's "Deploy a relay" from step 2.

## Cloud Firewall

The Cloud Firewall filters traffic before it reaches the server and is separate from ufw on the host; use both. It is stateful, drops every inbound packet no rule allows, and allows all outbound traffic while it has no outbound rules ([firewall FAQ](https://docs.hetzner.com/cloud/firewalls/faq/)). Create it once and attach it to both servers:

```sh
hcloud firewall create --name relay
hcloud firewall add-rule relay --direction in --protocol tcp --port 80 --source-ips 0.0.0.0/0 --source-ips ::/0
hcloud firewall add-rule relay --direction in --protocol tcp --port 443 --source-ips 0.0.0.0/0 --source-ips ::/0
hcloud firewall add-rule relay --direction in --protocol udp --port 7842 --source-ips 0.0.0.0/0 --source-ips ::/0
hcloud firewall add-rule relay --direction in --protocol tcp --port 22 --source-ips <your address>/32
```

Add no outbound rules: the relay needs Let's Encrypt and the package mirrors. The firewall tracks at most 80,000 concurrent connections per server, above the relay's 16,384 open files.

## UDP and blocked ports

Hetzner's documentation names outbound ports 25 and 465 as blocked by default on cloud servers, and describes no other port or protocol restriction and no UDP rate limit. Every location runs the same DDoS protection, whose details Hetzner gives only through a support request. The README's checks confirm that 80, 443 and 7842/udp reach the relay once the server is up.
