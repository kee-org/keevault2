# Dev web certificate (`app-dev.kee.pm`)

The dev stage of the web app is served from the developer's machine at `https://app-dev.kee.pm:8087` (`tool/dev_web.sh`,
`node tool/e2e_web/server.js --dev-local`). `dev_cert.sh` gets a Let's Encrypt certificate for that name and renews it
automatically, so this machine and other devices on the LAN trust it with no local CA and no manual steps after setup.

## How it works

- Let's Encrypt checks control of `app-dev.kee.pm` with a DNS-01 challenge: a TXT record at `_acme-challenge.app-dev.kee.pm`.
- That name is a CNAME to `_acme-challenge.development.keevault.pm`. The `development.keevault.pm` zone is hosted at deSEC,
  and the TXT record is written there. The `kee.pm` zone and its DNS provider credentials are never involved.
- [acme.sh](https://github.com/acmesh-official/acme.sh) (its `dns_desec` plugin in DNS alias mode) writes and removes the
  TXT record with a deSEC token, and fetches the certificate.
- The deSEC token can write that one TXT RRset and nothing else.
- Everything is outbound HTTPS. No port is opened and nothing on the machine has to be reachable from the internet.
- A cron job runs acme.sh twice a day. acme.sh only contacts Let's Encrypt when a renewal is due, at a time Let's Encrypt
  suggests (its renewal information service). If that is not available, it renews 29 days after issue, or one day before
  expiry if that comes first. Shorter certificate lifetimes therefore need no change here.

## One-off DNS setup (done)

These records already exist. They are listed here so that they can be checked or recreated:

| Where | Record |
| --- | --- |
| `keevault.pm` | `development` NS `ns1.desec.io.`, `ns2.desec.org.` (delegates the zone to deSEC) |
| `kee.pm` | `_acme-challenge.app-dev` CNAME `_acme-challenge.development.keevault.pm.` |
| deSEC | the zone `development.keevault.pm` (no records of its own are needed) |

A token for `dev_cert.sh` should be a deSEC token with:

- `perm_manage_tokens`, `perm_create_domain` and `perm_delete_domain` all false;
- a default policy without write permission;
- one policy with write permission for domain `development.keevault.pm`, subname `_acme-challenge`, type `TXT`.

`dev_cert.sh` warns if the token turns out to be unrestricted. Optional extras:

- a `max_unused_period`, such as 90 days: an unused token expires;
- `allowed_subnets`, if the machine has a fixed public address.

Give each developer machine its own token, so that one can be revoked without affecting the others.

## On each developer machine (Linux or macOS)

Needs `bash`, `git`, `curl`, `openssl` and `crontab`. `dig` is optional: it is used for a CNAME check.

```bash
tool/dev_cert/dev_cert.sh install   # pinned acme.sh release (commit checked), plus a cron job
tool/dev_cert/dev_cert.sh issue     # asks for the deSEC token without echoing it; takes a few minutes
tool/dev_cert/dev_cert.sh status    # expiry, next renewal, cron job, last cron run
tool/dev_web.sh --wasm              # uses the certificate automatically
```

### Files it creates

Everything is under `$KEEVAULT_DEV_DIR`, by default `~/.local/share/keevault-dev` (or `$XDG_DATA_HOME/keevault-dev`), with
mode 700:

- `acme/`: the acme.sh installation, its Let's Encrypt account key, and `account.conf`, which stores the deSEC token (mode 600).
- `tls/fullchain.pem` and `tls/key.pem`: rewritten on every renewal.

`tool/dev_web.sh` and `server.js --dev-local` use these `tls/` files unless `KEEVAULT_DEV_CERT` and `KEEVAULT_DEV_KEY` are set.

### After a renewal

Both servers read the certificate when they start. Restart a long-running one at some point after a renewal; the old
certificate is still valid for weeks at that point.

`tool/dev_web.sh` refuses to start with an expired certificate, and warns when it has less than 10 days left (`server.js`
warns in both cases). That warning is the sign that renewals are failing. Let's Encrypt no longer sends expiry emails.

### Other commands

| Command | Use |
| --- | --- |
| `dev_cert.sh renew --force` | renew now; any further arguments, such as `--debug 2`, go to acme.sh |
| `dev_cert.sh set-token` | after replacing the deSEC token |
| `dev_cert.sh install` | again after changing the pinned acme.sh version in the script (configuration and certificate are kept) |
| `dev_cert.sh uninstall` | removes the cron job and the whole directory; then delete the token at deSEC |

## Using it from other devices on the LAN

The certificate is publicly trusted, so phones, tablets and other computers accept it without any setup. Two things are needed:

1. **The name must resolve to the dev machine's LAN address on the other devices.** Use one of these:
   - a local DNS record on the router or LAN DNS server, for example dnsmasq or Pi-hole: `address=/app-dev.kee.pm/192.168.1.20`.
     Phones need this option. On Android, turn off Private DNS, which bypasses the LAN resolver.
   - a hosts file entry on desktop machines.
2. **The dev machine must accept connections on its LAN address:**
   - `tool/dev_web.sh` listens on the address `app-dev.kee.pm` resolves to on the dev machine itself. Map the name to the
     machine's LAN address in its own hosts file, not to `127.0.0.1`. Use a DHCP reservation so the address stays fixed.
   - `server.js --dev-local` listens on `127.0.0.1` unless `LISTEN_HOST` is set, for example `LISTEN_HOST=192.168.1.20`.
   - Allow inbound TCP 8087 from the LAN in the machine's firewall.

   To serve without opening a Chrome debug session, use `DEVICE=web-server tool/dev_web.sh`.

Do not publish a public DNS record for `app-dev.kee.pm`. The name is only meant to resolve on our own machines and LANs.

## Security notes

- **What a leaked token allows:** writing that one TXT record, which means getting a certificate for `app-dev.kee.pm`. Only
  the dev backend and dev bucket trust that origin, and the name never resolves publicly. It cannot change any other record,
  zone or account setting. Revoke it at deSEC; the next renewal will then fail and the `status` command will show it.
- **Private key:** it is generated on the machine, never leaves it, and is readable only by the user.
- **acme.sh itself:**
  - installed from a fixed release tag, and refused if the tag does not point at the expected commit;
  - automatic upgrades are off;
  - it is not added to the shell profile;
  - it gets its own cron entry, so any other acme.sh setup on the machine is left alone.
- **Token visible during renewals:** acme.sh's deSEC plugin passes the token to `curl` as a command-line argument. On a
  machine shared with other users, they could see it in the process list while a renewal runs.
- **Public logs:** the name `app-dev.kee.pm`, but nothing else, appears in public Certificate Transparency logs, as it did
  with the manually requested certificates.
- **Rate limit:** Let's Encrypt allows 5 certificates for the same name per week. Several machines issuing in the same week
  share that limit; renewals spread out naturally after that.
