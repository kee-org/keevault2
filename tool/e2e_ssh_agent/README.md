# SSH agent end-to-end test

`test/ssh_agent/e2e/ssh_agent_e2e_test.dart` runs the SSH agent on Linux against the real clients on this machine:

- the real `SshAgentController`, `SshKeyRegistry` and Unix listener, over an in-memory unlocked vault with three keys
  (Ed25519, ECDSA P-256 with a passphrase in the Password field, RSA-3072), with a fake UI that approves (or denies)
  and fake settings whose socket is in a temporary directory;
- `ssh-add -l`, `ssh-keygen -Y sign -U` and `ssh-keygen -Y verify`;
- `ssh` logins to a throwaway `sshd` (non-root, on 127.0.0.1, its own host key), one key at a time;
- `plink` logins (PuTTY, which sends no session binding);
- `git commit` with `gpg.format=ssh` and `git verify-commit`;
- locking the vault (cached list, failing signature within a 2 s unlock timeout) and unlocking again;
- agent forwarding (`ssh -A`): listing through the forwarded socket, and a login back to the same sshd, with the
  forwarded-request policy (refused by policy, denied, approved, and never remembered);
- a KeeAgent destination constraint on the sshd host key (allowed) and on another key (refused without a prompt).

The group skips with a reason when `ssh`, `ssh-add`, `ssh-keygen`, `git` or `sshd` is missing. The plink case skips when
plink is missing.

## Running

```bash
tool/e2e_ssh_agent/run.sh
```

Environment variables (all optional):

| Variable | Meaning |
|---|---|
| `SSHD` | path to `sshd` (default: `sshd` on PATH, else `/usr/sbin/sshd`) |
| `PLINK` | path to PuTTY's `plink` (default: `plink` on PATH) |
| `KV_SSH_CRYPTO_LIB` | the native signer library. Built from `native/kv_ssh_crypto` when unset and `cargo` is installed |
| `FLUTTER` | the Flutter command (default `fvm flutter`) |

Arguments are passed to `flutter test`, for example `tool/e2e_ssh_agent/run.sh --plain-name 'ssh-add'`.

Run it outside a sandbox: the test uses Unix sockets, starts `sshd` on a local port, and the Flutter SDK cache is
needed. Each case has a 3 minute limit and each process a 30 second limit. Every process is killed and every temporary
directory removed at tear down.

To skip the tests in ordinary runs, exclude the tag: `flutter test -x e2e`.

Example with the PuTTY tools from the scratch area used during development:

```bash
SSHD=/path/to/sshd PLINK=/path/to/plink tool/e2e_ssh_agent/run.sh
```

## Not covered here

These need a person at a real desktop, and are in the manual checklist (`reports/ssh_agent_manual_checks.md`): the tray,
the approval dialog as shown on screen, notifications, the Flatpak sandbox and its PID check, and macOS.
