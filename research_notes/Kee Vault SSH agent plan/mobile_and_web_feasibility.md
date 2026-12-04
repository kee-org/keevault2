# SSH authentication with vault-stored keys from the web app and the Android/iOS apps (feasibility, December 2026)

Scope: Kee Vault 2 web (Flutter Wasm PWA, strict CSP, fixed origin) and Android/iOS builds. Desktop builds get a normal SSH agent and are out of scope. Research date: 2026-12-04. Facts with a link were checked in this session. Statements marked "(prior knowledge, unverified here)" come from background knowledge and were not confirmed against a source in this session.

## Web 1: can a web page listen on a local socket? (Direct Sockets, Isolated Web Apps)

### Takeaway
No ordinary web page or PWA can listen on a Unix socket, named pipe or TCP port. Chrome's Direct Sockets API (`TCPSocket`, `TCPServerSocket`, `UDPSocket`) can, but only inside an Isolated Web App (IWA). As far as the documentation shows, an IWA can only be installed on admin-managed ChromeOS by enterprise policy (plus a developer-mode flag), and from Chrome 143 only apps on a Google-managed allowlist. A consumer IWA-based SSH agent is not viable in December 2026. Direct Sockets has no Unix domain sockets, so even an IWA would need a TCP-to-Unix-socket relay on the client.

### Cited Findings
- Direct Sockets is restricted to Isolated Web Apps, "ensuring that such power is only granted to trusted, explicitly installed applications". The manifest's `permissions_policy` must include `"direct-sockets"`, and `"cross-origin-isolated"` is required. Without the policy the constructors reject with `NotAllowedError`. — [Chrome for Developers: Direct Sockets](https://developer.chrome.com/docs/iwa/direct-sockets)
- Supported socket types are `TCPSocket` (outbound), `TCPServerSocket` (accepts incoming connections, each delivered as a `TCPSocket` from a ReadableStream; the doc's example binds to `'::'`), `UDPSocket` (connected and bound modes) and multicast UDP (needs the extra `direct-sockets-multicast` and `direct-sockets-private` policies). Unix domain sockets are not mentioned. Chrome 138 added Direct Sockets traffic to DevTools. — [Chrome for Developers: Direct Sockets](https://developer.chrome.com/docs/iwa/direct-sockets)
- Community projects run HTTP/WebSocket servers in Chrome with `TCPServerSocket` inside an IWA, which shows the server side works where IWAs can be installed. — [guest271314/direct-sockets-http-ws-server](https://github.com/guest271314/direct-sockets-http-ws-server); [maceip/socket.iwa](https://github.com/maceip/socket.iwa)
- The WICG spec is "planned as a part of the Isolated Web Apps proposal". A third-party issue tracker reports Direct Sockets shipped in Chrome 131 (desktop only), and that Mozilla's standards position is negative on both raw sockets and IWAs (Mozilla standards-positions #799, closed 2026-01-30). — [WICG Direct Sockets explainer](https://wicg.github.io/direct-sockets/docs/explainer.html); [remit-mail/reader issue #1073](https://github.com/remit-mail/reader/issues/1073) (secondary source)
- IWAs are initially limited to "Chrome Enterprise administered ChromeOS devices and select development partners", with plans to "expand this to additional partners and unmanaged and cross-platform devices in the future". End users get them only through an admin (Admin console, Web Bundle ID plus update manifest URL). Developers can install with the `chrome://flags/#enable-isolated-web-app-dev-mode` flag and `chrome://web-app-internals` (Chrome/ChromeOS 120+). The page describes no consumer install path. — [Chrome for Developers: IWA introduction](https://developer.chrome.com/docs/iwa/introduction.md.txt)
- The 2024 Intent to Ship for IWAs scoped the initial launch to ChromeOS only. A sub-apps feature was "implemented on desktop platforms" but "only available to end users on platforms that support Isolated Web Apps, which is currently only ChromeOS". — [blink-dev: Intent to Ship: Isolated Web Apps](https://groups.google.com/a/chromium.org/g/blink-dev/c/iMfYonTs414/m/tgT7z51CBAAJ); [blink-dev: Ready for Developer Testing: Sub apps](https://groups.google.com/a/chromium.org/g/blink-dev/c/3fAAcLVxA3Y)
- From Chrome 143, only IWAs on a Google-managed allowlist can be installed or updated through admin policy on ChromeOS. The restriction will apply to Windows, Mac and Linux "starting from their initial support for Isolated Web Apps", which implies that managed IWA support on those platforms had not launched when this was written. — [Chrome for Developers: IWA allowlist](https://developer.chrome.com/docs/iwa/allowlist); [blink-dev PSA: IWA allowlist for managed installations](https://groups.google.com/a/chromium.org/g/blink-dev/c/iTCPaBw6HxU/m/xSwr3FDWAgAJ)
- Google's enterprise help documents `IsolatedWebAppInstallForceList` ("automatically installs specific IWAs without user interaction"). The search result did not give a per-OS support table. — [Chrome Enterprise Help: Automatically install web apps and IWAs](https://support.google.com/chrome/a/answer/9367354?hl=en)
- Chrome 144 release notes list IWA Direct Sockets multicast on Android, ChromeOS, Linux, macOS and Windows, and the Chrome 152 beta (July 2026) lists IWA sub apps and unframed display mode. These listings do not by themselves show that consumers can install IWAs on those platforms. — [Chrome 152 beta](https://developer.chrome.com/blog/chrome-152-beta); [Chrome Enterprise release notes](https://support.google.com/chrome/a/answer/7679408)

### Inferences
- An IWA build of Kee Vault would be a separate signed web bundle at an `isolated-app://` origin, not `https://` at our fixed origin. It would have its own storage (IndexedDB) and could not be the existing PWA. It could only reach users whose admin force-installs it, and from Chrome 143 only if Google allowlists it. That rules it out for a consumer product today.
- If IWAs ever reach unmanaged desktops, an IWA could run a loopback `TCPServerSocket` that speaks the SSH agent protocol (RFC 9987, see below). `ssh` needs a Unix socket or named pipe, so users would still run a relay (`socat UNIX-LISTEN:$SSH_AUTH_SOCK,fork TCP:127.0.0.1:port`, or `npiperelay` on Windows), and any local process could connect to the TCP port unless we add pairing. At that point the desktop build is simpler and safer. Effort: high, with uncertain distribution. Recommendation: monitor, do not build.
- IWAs are Chromium-only. Firefox is negative on the approach and Safari's position is unknown, so this can never be a cross-browser feature.

### Gaps
- No primary source found confirming that, as of December 2026, IWAs are installable by consumers, or even by policy, on Windows, macOS or Linux. The documentation still describes managed ChromeOS. Treat desktop IWA availability as "not launched / unconfirmed".
- No primary source on loopback-only binding or port restrictions for `TCPServerSocket` (the docs don't mention any).

## Web 2: browser extension and native helper paths (Native Messaging, localhost bridges), and what existing password managers do

### Takeaway
No mainstream password manager provides an SSH agent from its web app or browser extension. Bitwarden's agent is desktop-only, and 1Password has no agent on mobile or web. Bridging the web app to `SSH_AUTH_SOCK` requires a native helper on the client (a Native Messaging host launched by an extension, or a localhost bridge). Once a native helper is needed, the Kee Vault desktop app (which will have a real agent) is the better product. A localhost bridge reached directly from the web page now also hits Chrome's Local Network Access permission (Chrome 142+).

### Cited Findings
- Bitwarden's SSH agent is a desktop app feature (release 2025.1.2 or newer). It exposes a local socket that SSH clients use, and supports listing keys, signing and agent forwarding. The browser extension can store, create and autofill the public part of SSH key items, and the mobile apps can view and edit them, but neither acts as an agent. — [Bitwarden Help: About SSH](https://bitwarden.com/help/about-ssh/); [Bitwarden Help: SSH agent (PDF)](https://bitwarden.com/pdf/help-ssh-agent.pdf)
- Bitwarden community users have requested SSH agent support on Android and iOS, which shows it does not exist there. — [Bitwarden community: SSH agent on mobile apps](https://community.bitwarden.com/t/ssh-agent-on-mobile-apps-android-ios/82725)
- Bitwarden's design notes say that on Unix the agent identifies the connecting process with `SO_PEERCRED`, which gives the PID. That is the kind of caller check a web or relay bridge loses. — [Bitwarden contributing docs: SSH agent deep dive](https://contributing.bitwarden.com/architecture/deep-dives/ssh/agent)
- 1Password has no SSH agent on iOS or Android. Users have asked for it since 2023, and forum replies say the desktop agent's integration "does not translate directly to Android's app model". — [1Password community: feature request Android and SSH](https://www.1password.community/discussions/developers/feature-request-android-and-ssh/145149); [1Password community: 1Password iPad SSH](https://www.1password.community/developers-69/1password-ipad-ssh-25341)
- The SSH agent protocol is now standardised as RFC 9987 (from draft-ietf-sshm-ssh-agent). The agent is reached through `$SSH_AUTH_SOCK` (a Unix domain socket), and OpenSSH for Windows uses the named pipe `\\.\pipe\openssh-ssh-agent`. — [RFC 9987](https://www.rfc-editor.org/rfc/rfc9987); [Smallstep: SSH agent explained](https://smallstep.com/blog/ssh-agent-explained/)
- Chrome 142 introduced the Local Network Access permission prompt. A public origin connecting to loopback (127.0.0.0/8, ::1, localhost) needs the permission (from Chrome 145 split out as `loopback-network`), only secure contexts may ask, and page-to-localhost requests are gated. A Chromium extensions thread reports extensions hitting localhost also got permission errors in Chrome 142. — [Chrome blog: Local Network Access (June 2025)](https://developer.chrome.com/blog/local-network-access); [Chrome guidance: Local Network Access](https://developer.chrome.com/docs/modern-web-guidance/guides/security/local-network-access); [blink-dev: Intent to Ship LNA](https://groups.google.com/a/chromium.org/g/blink-dev/c/cwu_RUmBpzY); [chromium-extensions: LNA restrictions](https://groups.google.com/a/chromium.org/g/chromium-extensions/c/pUDh8RiTjJk)

### Inferences
- **Native Messaging path** (prior knowledge of the Native Messaging design, not re-verified here): the Kee extension declares `nativeMessaging`, and a small native host (installed with a per-browser host manifest naming the extension ID) listens on `SSH_AUTH_SOCK` or the Windows pipe and forwards agent requests as JSON over stdio to the extension. The extension forwards them to the Kee Vault tab over the existing DOM-event bridge (`lib/kprpc/transport/event_session.dart`, active-tab-lock holder only), and the web app signs in Wasm (Ed25519/ECDSA/RSA in Dart) after a user confirmation. Limits: the user must install a native binary per OS and per browser, the agent works only while a Kee Vault tab is open and unlocked, and there are three hops (ssh, host, extension, page). Chrome only launches a native host when the extension calls `connectNative`, so the extension has to keep a port open for the host to keep listening. Effort: medium to high (installer and signing per OS plus extension changes), for users who could run the desktop app instead. Low value.
- **Direct localhost bridge** (helper serves a WebSocket on 127.0.0.1 and the Kee Vault page connects): this works around the lack of a listening API, but it needs the LNA permission prompt, an `Origin` header check, a Host-header check against DNS rebinding, and a pairing secret (Kee Vault already does SRP pairing for its desktop KeePassRPC WebSocket server, `session/secure_session.dart`, which could be reused in reverse). Our strict CSP `connect-src` would need `ws://127.0.0.1:<port>` added. Same verdict as Native Messaging: it requires installing a native helper, so it duplicates the desktop agent.
- Security points for any bridge: the signing request must show the user which key and (where known) which host or session is asking, because a web-hosted signer cannot use `SO_PEERCRED`-style peer identification. Use OpenSSH's session-bind extension data if we want host binding. Agent forwarding through such a bridge widens exposure.

### Gaps
- No evidence found of any shipping "ssh-agent over WebSocket to a web page" product, or of a "kee-ssh-bridge". These appear to be ideas only.
- Did not verify current Native Messaging behaviour in Firefox and Safari for this use case, or whether LNA applies to WebSockets opened from extension service workers.

## Web 3: web-based SSH clients that accept an external signer (Chrome Secure Shell / nassh and others)

### Takeaway
Chrome's Secure Shell extension (nassh, libapps) is the only well-known browser SSH client with a pluggable external agent. Its `--ssh-agent=<extension id>` relay option forwards all auth requests to another extension. A future Kee extension could act as that agent and relay to the Kee Vault web tab over the existing bridge. This is technically feasible without native code, but the audience is small (mainly ChromeOS users of Secure Shell).

### Cited Findings
- nassh option `--ssh-agent=<extension id>`: "The extension to use as an ssh agent. All auth requests will be forwarded from the ssh session to this extension for processing. It can be used to manage keys or certificates or anything else an ssh agent can." There is also `--ssh-agent=gsc` (built-in JS agent backend for OpenPGP smart cards, which needs the Smart Card Connector app) and a `stub` test backend. — [libapps nassh docs: options.md](https://chromium.googlesource.com/apps/libapps/+/HEAD/nassh/docs/options.md)
- The original 2014 announcement (Secure Shell dev 0.8.31.2) says `--ssh-agent=app-id` connects "to an ssh-agent at the specified app id, using chrome.runtime.connect", uses "the standard ssh-agent protocol with a minimal wrapper to make it work over chrome ports", and adds `-A` (agent forwarding). The reference client code is `nassh_stream_sshagent_relay.js`. — [chromium-hterm mailing list (2014)](https://groups.google.com/a/chromium.org/d/msg/chromium-hterm/iq-AuvRJsYw/QVJdCw2wSM0J)
- Maintenance status: the Chrome App version is deprecated ("All users (including on Chrome OS) should migrate to the extension version"). The extension was already Manifest V3, so the 2024 MV2 phase-out did not affect it. It moved from NaCl to WebAssembly and requires Chrome 108+. The migration timeline was last updated around late 2024. — [libapps: Chrome Apps Deprecation / app-to-ext migration](https://chromium.googlesource.com/apps/libapps/+/HEAD/nassh/docs/app-to-ext-migration.md); [Chrome Web Store: DEPRECATED Secure Shell App](https://chrome.google.com/webstore/detail/pnhechapfaindjhompbnflcldabbghjo)
- OpenSSH's `webauthn-sk-ecdsa-sha2-nistp256@openssh.com` signature type exists because "WebAuthn APIs don't permit bare FIDO signatures and instead implicitly include web-origin information in the signed data". It is aimed at browser-based SSH clients using FIDO keys through WebAuthn. — [OpenSSH PROTOCOL.u2f](https://fuchsia.googlesource.com/third_party/openssh-portable/+/refs/heads/main/PROTOCOL.u2f)

### Inferences
- How it could work: nassh calls `chrome.runtime.connect(<Kee extension id>)`, and the Kee extension (which would need to accept external connections from nassh's extension ID) relays agent-protocol messages to the Kee Vault tab over the DOM-event bridge. The vault signs and the reply returns. No native code is needed. Effort: medium (extension work plus an agent-protocol implementation in Dart, which the desktop agent needs anyway, so it can be shared). Value: niche. The Secure Shell extension's maintenance looks steady but low-activity, and I found no 2025 or 2026 news about it.
- Other browser SSH products (Cloudflare's browser-rendered SSH, Tailscale SSH console) authenticate with their own identity or short-lived certificates, not user agents (prior knowledge, unverified here). I found no evidence that they accept an external signer, so they are not integration targets.
- WebAssembly SSH clients embedded in a web page could call a JS signing hook, but only if Kee Vault ships the client itself. Building an in-app SSH terminal is a different product, though it is the one route where a web-only agent is trivially "feasible".

### Gaps
- Could not confirm whether nassh is still actively released in 2026, or its current external-agent message format (beyond the 2014 description and the code file name).
- Did not verify the extension ID nassh uses, or whether Firefox has any equivalent.

## Web 4: the WebAuthn / passkey route

### Takeaway
WebAuthn cannot sign SSH challenges with a key stored in the vault. OpenSSH's `webauthn-sk-*` support verifies FIDO authenticator signatures over origin-bound client data, and the private key lives in the authenticator, not as an exportable vault key. This is a separate design (vault as passkey provider holding sk-style credentials), not "use my existing ed25519 key", and no mainstream SSH client uses passkey providers for this today.

### Cited Findings
- `webauthn-sk-ecdsa-sha2-nistp256@openssh.com` has the same encoding as `sk-ecdsa` plus origin, clientData and extensions fields. sshd can verify it. — [OpenSSH PROTOCOL.u2f](https://fuchsia.googlesource.com/third_party/openssh-portable/+/refs/heads/main/PROTOCOL.u2f)
- On openssh-unix-dev (2022), the OpenSSH client could pack this signature type, which the server already validated. A proposed SecurityKeyProvider bridging to a platform's browser WebAuthn API drew a maintainer response that they didn't see how it would be used within OpenSSH itself. — [openssh-unix-dev (Jan 2022)](https://lists.mindrot.org/pipermail/openssh-unix-dev/2022-January/039901.html); [openssh-unix-dev (May 2021)](https://lists.mindrot.org/pipermail/openssh-unix-dev/2021-May/039336.html)
- A 2025 research paper ("Ssh-Passkeys", arXiv 2507.09022) proposes passwordless SSH login with WebAuthn passkeys and says it is the first such integration it knows of, which suggests no mainstream product does this. — [arXiv 2507.09022](https://arxiv.org/html/2507.09022v1)

### Inferences
- A vault-stored OpenSSH key (ed25519/RSA/ECDSA) produces raw SSH signatures. WebAuthn only gives a web page assertions from credentials scoped to its relying-party ID, with origin-bound client data, and gives no access to key material. The vault cannot use WebAuthn to sign arbitrary SSH data with a key it already holds.
- Theoretical future: if Kee Vault became a passkey provider (iOS credential provider, Android Credential Manager), it could hold P-256 credentials whose public keys are registered on servers as `sk-ecdsa`/`webauthn-sk` keys. The SSH client would then need a WebAuthn/FIDO client path (OpenSSH uses CTAP to hardware keys, not platform passkey APIs). This is research-grade and not recommended.

### Gaps
- Did not verify whether any 2026 SSH client (for example Blink, which has a GitHub issue on WebAuthn/sk keys) uses platform passkey providers for SSH auth.

## Web 5: conclusion for the web

### Takeaway
A web-only SSH agent usable by ordinary `ssh` is **impossible** in an ordinary browser tab or PWA in December 2026. It is **possible with a native helper** (Native Messaging host or localhost bridge; medium to high effort, low value because the desktop app covers the same users better). It is **possible in an IWA** only for admin-managed ChromeOS fleets on Google's allowlist, which is not a consumer route. The one no-native-code route is **acting as an agent for Chrome Secure Shell via the Kee extension** (medium effort, niche).

### Cited Findings
- See the findings above: IWA-only Direct Sockets with no Unix sockets ([Direct Sockets](https://developer.chrome.com/docs/iwa/direct-sockets)), IWAs on managed ChromeOS only ([IWA introduction](https://developer.chrome.com/docs/iwa/introduction.md.txt)), nassh external agent option ([nassh options](https://chromium.googlesource.com/apps/libapps/+/HEAD/nassh/docs/options.md)), LNA gating of loopback ([Chrome LNA](https://developer.chrome.com/blog/local-network-access)).

### Inferences
- Ranking (most to least feasible):
  1. Kee extension as nassh agent (no native code; niche).
  2. Native Messaging helper bridging `SSH_AUTH_SOCK` to the web tab (works in all Chromium and Firefox; needs per-OS installer; duplicates desktop).
  3. Localhost WebSocket bridge (same plus the LNA prompt and rebinding hardening).
  4. IWA with `TCPServerSocket` plus a socat/npiperelay shim (blocked by IWA distribution).
  5. WebAuthn (not applicable to vault-stored keys).
- Practical recommendation: on the web, support SSH key *items* (store, generate, copy or export the public key, autofill the public key into GitHub/GitLab forms as Bitwarden does), and point users to the desktop app for agent use.

### Gaps
- Firefox and Safari equivalents were not researched beyond Mozilla's negative position on raw sockets and IWAs.

## Mobile 1: Android, how SSH clients consume external keys and whether Kee Vault can be a provider

### Takeaway
Android has no system-wide "SSH agent provider" API. The closest existing ecosystem is OpenKeychain plus OkcAgent, a bridge that gives Termux's OpenSSH an `SSH_AUTH_SOCK` backed by OpenKeychain's keys through an Android app. It is small, dormant (last F-Droid release 0.2.3, November 2020) and removed from Play. Tergent does something similar with the Android Keystore through PKCS#11. Popular GUI clients (Termius, JuiceSSH, ConnectBot) use their own key stores. Kee Vault could technically expose an IPC service, but it would only help clients written to call it. The realistic targets are Termux (via a small okc-style CLI) and possibly an OpenKeychain-compatible API.

### Cited Findings
- OkcAgent is "a bridge/proxy between Termux and OpenKeychain". `okc-ssh-agent` (run as `eval $(okc-ssh-agent)`) sets `SSH_AUTH_SOCK` for ssh. It also has `okc-gpg` for limited GPG operations. You need both the Android app and the Termux package `okc-agents`. The app was removed from the Play Store "because Google requires a privacy policy" and is on F-Droid and GitHub. — [DDoSolitary/OkcAgent (GitHub)](https://github.com/DDoSolitary/OkcAgent); [F-Droid: OkcAgent](https://f-droid.org/en/packages/org.ddosolitary.okcagent/)
- Latest OkcAgent release found: 0.2.3 (November 2020), Android 6.0+. — [IzzyOnDroid repo listing](https://apt.izzysoft.de/ftp/repo/fdroid/index/apk/org.ddosolitary.okcagent?repo=main)
- Tergent is a PKCS#11 library for Termux backed by the Android Keystore. Keys are generated with Termux:API's keystore commands, ssh uses it with `-I`, and a biometric prompt is possible through the Termux fingerprint API. — [danog/tergent](https://github.com/danog/tergent)
- Termius uses its own built-in agent with per-host agent forwarding, not an OS agent. Recent iOS versions stop background processes after about 20 to 30 seconds, and Termius recommends Live Activities (iOS) or disabling battery optimisation (Android) to keep sessions alive. — [TermAI blog: SSH agent forwarding from phone](https://termai.sh/blog/ssh-agent-forwarding-from-phone) (third-party vendor blog); [Termius: tips for mobile](https://termius.com/blog/8-tips-for-using-ai-agents-on-mobile-in-termius)
- Bitwarden and 1Password provide no SSH agent on Android. — [Bitwarden community](https://community.bitwarden.com/t/ssh-agent-on-mobile-apps-android-ios/82725); [1Password community](https://www.1password.community/discussions/developers/feature-request-android-and-ssh/145149)

### Inferences
- OpenKeychain exposes its keys to other apps through the OpenPGP API (an AIDL bound service, `org.openintents.openpgp`), which includes an SSH authentication action used by OkcAgent (prior knowledge, unverified here). An app implementing a compatible service could in principle serve OkcAgent-style clients. In practice, cloning OpenKeychain's API identity is fragile and confusing for users.
- Most practical Android design: Kee Vault exposes an **exported bound service** (AIDL or Messenger) or a **result-returning Activity** that takes "list identities" or "sign(data, flags, keyBlob)" requests from callers it has allowlisted (checked with `Binder.getCallingUid()` and the package signature). A small Termux-side binary (as OkcAgent does) listens on a Unix socket inside Termux's sandbox, sets `SSH_AUTH_SOCK`, and wakes Kee Vault for each request with `am start`/`am broadcast` (or Termux:API style). The user approves in Kee Vault, which must be unlocked or use quick unlock. Flutter can do this with a Kotlin platform-side service plus a MethodChannel into the Dart signing code. The Flutter engine must be running, as it is for autofill (`AutofillActivity`) today, so the request would launch an Activity with a FlutterEngine rather than sign in a pure background service.
- Unix sockets between apps: each app runs under its own UID with SELinux MLS categories (targetSdk 28+), so filesystem Unix sockets in another app's private directory are not reachable. Abstract-namespace sockets are not protected by file permissions, but SELinux policy and categories restrict cross-app connections on modern Android (prior knowledge, unverified here). The reliable design keeps the socket inside the client app's sandbox and uses Binder/intents to reach Kee Vault, which is what OkcAgent appears to do.
- The hardware-backed Keystore is not applicable to keys imported from the vault for Kee Vault's needs: the key must stay portable and sync through the KDBX, so Keystore could at most wrap a local cache key, not hold the SSH private key non-exportably.
- GUI clients (Termius, JuiceSSH, ConnectBot) would need to add support for a Kee Vault API. That is unlikely unless a standard emerges. Users could export a key from Kee Vault into those apps, which is a key-copy workflow, not an agent.
- Feasibility rating: **possible**, for Termux users and any client that opts in. Effort: medium (Kotlin service, Termux helper binary, approval UI, Dart agent-protocol/signing shared with desktop). Reach: small.

### Gaps
- Could not verify OkcAgent's exact IPC mechanism (the README does not describe it; the source was not read). Whether it uses intents plus a loopback TCP connection back to Termux, or Binder only, is unconfirmed.
- Did not verify current ConnectBot (1.9.x/2.x) support for OpenKeychain or external agents, or JuiceSSH's status.
- Did not confirm current Android SELinux rules for cross-app abstract sockets.

## Mobile 2: iOS, how clients hold keys, and whether there is any extension point

### Takeaway
iOS SSH clients (Blink Shell, Secure ShellFish, Termius, Prompt) each keep keys in their own keychain or Secure Enclave and run an in-app agent only for forwarding to remote servers. iOS has no inter-app socket or system "signing provider" extension point for SSH keys. Kee Vault cannot act as an agent for other iOS SSH apps. The only ways to get keys from Kee Vault into them are copy, export or share (Files, share sheet, clipboard), or vendor-specific integrations, such as a URL-scheme or x-callback signing round-trip, that a client app would have to adopt.

### Cited Findings
- Secure ShellFish has an agent that includes keys marked "Included in Agent", for regular and Secure Enclave keys. The agent serves SSH agent forwarding to remote hosts. — [App Store: Secure ShellFish](https://apps.apple.com/me/app/ssh-client-secure-shellfish/id1336634154)
- Blink Shell supports Secure Enclave keys (non-extractable, sign-only), certificates and agent forwarding. Prompt documents Secure Enclave keys that cannot be exported or synced. These come from third-party reviews. — [Shell Drop: best iOS SSH clients 2026](https://shelldrop.sh/blog/best-ios-terminal-app/); [Everpod guide: SSH from your iPhone](https://everpod.ai/guides/ssh-from-your-phone) (third-party)
- Termius uses its own built-in agent, and recent iOS kills background processes after about 20 to 30 seconds. — [TermAI blog](https://termai.sh/blog/ssh-agent-forwarding-from-phone) (third-party)
- No SSH agent in 1Password or Bitwarden on iOS. — [1Password community: iPad SSH](https://www.1password.community/developers-69/1password-ipad-ssh-25341); [Bitwarden community](https://community.bitwarden.com/t/ssh-agent-on-mobile-apps-android-ios/82725)

### Inferences
- iOS credential provider extensions (which Kee Vault already ships in `ios/KeeVaultAutofill/`) cover passwords, passkeys and, from iOS 18, verification codes. Apple has not, as far as I know, added an SSH key or arbitrary-signing credential type in iOS 18, 19 or 26 (prior knowledge, unverified here; no source found either way).
- App Groups share data only between apps from the same developer team, so they cannot expose keys to Blink or Termius. A File Provider extension could expose a private key file to other apps' document pickers, but that is an export (and a security downgrade), not an agent.
- A URL-scheme or x-callback "sign this" round-trip is technically possible but needs each client to implement it, and switching apps for every signature is poor UX. No client supports it, and it is not recommended.
- Feasibility rating: **not feasible as an agent for other iOS apps**. Kee Vault iOS can offer key storage, generation and public-key export, and could later serve as the signer in a phone-as-authenticator design (below).

### Gaps
- No primary Apple source checked for iOS 26 credential provider types. Treat "no SSH/signing extension point" as strong inference, not a verified fact.
- Vendor docs for Blink, Termius and Prompt were not fetched directly. Their findings rely on the App Store listing and third-party reviews.

## Mobile 3: phone as a remote signer for a desktop SSH client (Krypton-style)

### Takeaway
There is a working precedent. Krypton (kr) put SSH keys on the phone and had a desktop agent shim relay sign requests for approval on the phone. Kryptco was acquired by Akamai, the Krypton iOS app is unmaintained, and the successor `akr` agent uses Akamai MFA as a push-based FIDO2 authenticator (still beta). For Kee Vault this is the most realistic way for a mobile app to take part in SSH authentication. It needs a small desktop shim (or the Kee Vault desktop app) and a relay, which Kee Vault's sync service or a direct LAN/WebSocket pairing could provide.

### Cited Findings
- The Krypton iOS repo says: "This project is not maintained. Please migrate to Akamai MFA." — [kryptco/krypton-ios](https://www.github.com/kryptco/krypton-ios)
- `akr` is Akamai's "Krypton" SSH agent, successor to `kr`. It uses the phone as a push-based FIDO2 authenticator for SSH and is in beta. — [akamai/akr](https://github.com/akamai/akr); [Akamai TechDocs: Krypton akr FIDO2 SSH agent (beta)](https://techdocs.akamai.com/mfa/docs/akr-fido2-ssh-agent); [Akamai/Linode guide: FIDO2 authenticator and akr](https://www.akamai.com/cloud/guides/secure-instance-with-fido2-key/)
- Kryptco became part of Akamai (2021), and Krypton features were carried into Akamai MFA with SSH key management in beta. — [kryptco announcement](https://www-kryptco.netlify.app); [Akamai MFA FIDO2 blog (JP)](https://www.akamai.com/ja/blog/security/akamai-mfa-fido2)
- Forwarding from a phone to a Mac running 1Password can trigger a 1Password approval prompt on the Mac, which hangs scripts when nobody is at the machine. That illustrates the UX problem of approvals on the wrong device. — [1Password community: SSH agent forwarding to my Mac](https://www.1password.community/discussions/developers/ssh-agent-forwarding-to-my-mac/146477)

### Inferences
- How it could work for Kee Vault: a desktop shim (a tiny CLI, or the Kee Vault desktop app in "remote signer" mode) listens on `SSH_AUTH_SOCK`. For each request it sends an end-to-end-encrypted request (paired once by QR code, for example with SRP as in Kee Vault's KeePassRPC pairing) through a relay. The relay could be the Kee Vault service with push notifications (APNs/FCM), or a direct LAN WebSocket. The phone shows "Sign in to host X with key Y?", the user approves with biometrics, and the signature goes back.
- Constraints: push notifications need server infrastructure and APNs/FCM integration. iOS background limits mean the user opens the app from the notification, or a Notification Service/Content extension signs (the extension would need the KDBX and key via the App Group, as the autofill extension does today, and would sign in Swift in `ios/KdbxSwift/`). Latency must stay under SSH auth timeouts, which by default allow a couple of minutes for login (prior knowledge).
- Value: moderate. It helps users at machines where Kee Vault desktop isn't installed or unlocked, and mirrors a known product pattern. Effort: high (relay service, push, pairing, shim distribution, approval UX, iOS extension signing). If the desktop app exists, most users get more from the desktop agent. Treat this as a later option.
- The web app could in principle also be the signer in this design (a desktop shim relaying to an open Kee Vault web tab through the service), but it only works while a tab is open, and it still needs the shim.

### Gaps
- Did not verify Akamai `akr` current release status or the exact wire design. Did not research Secretive (macOS Secure Enclave agent) or a "Secretive for iOS".

## Mobile 4: overall ranking of web and mobile options

### Takeaway
Ranked by feasibility for Kee Vault (December 2026):
1. Everywhere, low effort: SSH key items (store, generate, show or copy the public key, autofill the public key, export in OpenSSH format) on web, Android and iOS. The agent lives on desktop.
2. Android plus Termux, medium effort: an OkcAgent-style Termux helper plus an exported, caller-checked Kee Vault service or Activity that signs after user approval.
3. Web plus Chrome Secure Shell, medium effort, niche: the Kee extension registered as an `--ssh-agent=<extension id>` backend, relaying to the Kee Vault tab.
4. Phone as remote signer for a desktop shim, high effort: Krypton/akr-style, with pairing plus a relay or push.
5. Web plus Native Messaging or a localhost bridge, medium to high effort, low value: it duplicates the desktop agent.
6. IWA with Direct Sockets: blocked by distribution (managed ChromeOS and allowlist only).
7. iOS as an agent for other iOS apps, and WebAuthn with vault keys: not feasible.

### Cited Findings
- Supporting sources are cited in the sections above. Key ones: [Direct Sockets](https://developer.chrome.com/docs/iwa/direct-sockets), [IWA introduction](https://developer.chrome.com/docs/iwa/introduction.md.txt), [IWA allowlist](https://developer.chrome.com/docs/iwa/allowlist), [nassh options](https://chromium.googlesource.com/apps/libapps/+/HEAD/nassh/docs/options.md), [OkcAgent](https://github.com/DDoSolitary/OkcAgent), [Bitwarden About SSH](https://bitwarden.com/help/about-ssh/), [akamai/akr](https://github.com/akamai/akr), [Chrome LNA](https://developer.chrome.com/blog/local-network-access), [RFC 9987](https://www.rfc-editor.org/rfc/rfc9987).

### Inferences
- A shared Dart implementation of the agent protocol (RFC 9987 message parsing, ed25519/ECDSA/RSA signing including `rsa-sha2-256/512`, and OpenSSH private key parsing from vault entries) is the reusable core. Desktop, Android (via the Termux bridge), the nassh relay and the remote-signer design can all call it. Build it for desktop first.
- Every non-desktop route needs a confirmation UI per signature (or per session), because the caller cannot be strongly identified.

### Gaps
- No market data on how many Kee Vault users use Termux, Chrome Secure Shell or ChromeOS. Prioritising routes 2 to 4 depends on that.
