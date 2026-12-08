# Device approval relay: API specification (protocol v2)

For the backend team. This describes what the Kee Vault app expects from the relay behind "Approve from your phone".
The app side is in `lib/device_approval/`. The wire strings and layouts in `lib/device_approval/device_approval_crypto.dart`
are the reference: where this document and that file disagree, the Dart file is right and this document needs fixing.

## Purpose and threat model

A locked Kee Vault on the web or desktop (the requester) asks the user's phone (the Kee Vault mobile app, unlocked,
the approver) to send it the vault credentials, so the user does not have to type the master password. It works
without WebAuthn, so it covers browsers where PRF is unavailable.

What the relay can see and do:

- It sees the requester's commitment, a SHA-256 hash of the poll secret, the account hash (`emailHashed`), the device
  description the user sees, timestamps, the two public keys once they are revealed, and the approver's ciphertext.
- It never sees a private key, the poll secret, or the vault credentials in clear. The payload is encrypted end to
  end from the approver's phone to the requester.
- The relay can try to substitute keys, so that the two phones end up with different codes or one phone encrypts to a
  key the relay controls. The 6-digit code, typed by the user from one screen into the other, defeats that. It only
  works if the relay cannot choose its keys after seeing the other side's key. The protocol enforces that order.

Why a commitment. In the simpler design, both sides derive the code from the requester's public key, and the relay
picks the request id. A malicious relay then tries about a million X25519 keys until one gives the code the requester
shows, and swaps it in. The user's comparison passes. The protocol closes that gap in two steps:

1. The requester sends only `commitment = SHA-256('kv-approve-v2|commit|' || pubR)` when it creates the request. It
   does not send pubR. The relay cannot later offer a different key that matches the commitment.
2. The approver takes the request with its own public key pubA before the requester reveals pubR. The code is
   `SAS(requestId, pubR, pubA)`. The relay has to commit to a fake pubA before it sees pubR, and to a fake pubR (through
   the commitment) before it sees pubA. Either way one side's input is fixed before the relay sees what it must match.
   The chance of a match is about 1e-6 per attempt. The approver allows three attempts, and each request can be
   accepted only once.

The relay must enforce the parts it can: the commitment check at reveal, one accept per request, and the reveal only
after accept. The approver checks the commitment again, so the app still holds if the relay does not.

Requests are one-shot. Each expires 2 minutes after creation and is never reused.

## Conventions

- All binary values are base64url without padding (RFC 4648 section 5). Decoders should accept missing padding.
- Request and response bodies are JSON. Errors use the status codes below with body `{"error": "<code>"}`.
- Timestamps are RFC 3339 UTC strings.
- Public keys are 32 bytes (X25519). `commitment` and `pollTokenHash` are 32 bytes (SHA-256). `iv` is 12 bytes.

## Endpoints

Paths sit under the existing Kee Vault service. The requester endpoints need no token (the requester is locked). The
approver endpoints need `Authorization: Bearer <access token>`, the same token the account uses elsewhere.

### 1. Create a request (no token)

`POST /device-approval/requests`

```json
{
  "emailHashed": "string, the account's hashed email as the app computes it",
  "commitment": "base64url, 32 bytes, SHA-256('kv-approve-v2|commit|' || pubR)",
  "pollTokenHash": "base64url, 32 bytes, SHA-256 of the poll secret",
  "deviceDescription": "string, at most 100 characters, shown to the user"
}
```

Response `201`:

```json
{ "requestId": "opaque string, at least 128 bits of randomness", "expiresAt": "2026-12-08T10:02:00Z" }
```

The relay always returns `201` for a well-formed request, whether or not an account with `emailHashed` exists. A
request for an unknown account is stored like any other, is never listed to anyone, and is never accepted. This stops
the endpoint from revealing which accounts exist.

### 2. Poll a request (no token; the poll secret is the credential)

`POST /device-approval/requests/{requestId}/poll`

Request: `{ "pollSecret": "base64url, 32 bytes, the secret whose SHA-256 was sent at creation" }`

Response `200`, not yet accepted: `{"state": "pending"}`

Response `200`, accepted (the approver's public key, and it stays so until the outcome is known):

```json
{ "state": "accepted", "approverPublicKey": "base64url, 32 bytes, pubA" }
```

Response `200`, approved (the sealed payload, once):

```json
{
  "state": "approved",
  "approverPublicKey": "base64url, 32 bytes, pubA",
  "sealed": { "approverPublicKey": "base64url", "iv": "base64url, 12 bytes", "ciphertext": "base64url" }
}
```

Response `200`, `{"state": "denied"}` or `{"state": "expired"}`.

Check the secret with a constant-time comparison: `SHA-256(pollSecret) == stored pollTokenHash`. On a mismatch or an
unknown `requestId`, return `404 not-found`. Do not distinguish the two.

### 3. Reveal the requester's key (no token; the poll secret is the credential)

`POST /device-approval/requests/{requestId}/reveal`

```json
{
  "pollSecret": "base64url, 32 bytes",
  "requesterPublicKey": "base64url, 32 bytes, pubR"
}
```

Response `204`. Valid only when the request is accepted and not yet revealed. The relay must check that
`SHA-256('kv-approve-v2|commit|' || pubR)` equals the stored `commitment`, and refuse with `400 commitment-mismatch` if it
does not. Then it stores pubR. A second reveal is `409 conflict`. A reveal before accept is `409 conflict`.

### 4. Cancel a request (no token; the poll secret is the credential)

`POST /device-approval/requests/{requestId}/cancel`

Request: `{ "pollSecret": "..." }`. Response `204`. Marks the request cancelled and deletes its ciphertext. The app calls
this only when the user cancels, and it is best effort. A mismatch is `404 not-found`, as for poll.

This is a `POST` rather than a `DELETE` with a body, because many clients and proxies drop bodies on `DELETE`.

### 5. List pending requests (Bearer token)

`GET /device-approval/pending`

Response `200`:

```json
{
  "requests": [
    {
      "requestId": "string",
      "commitment": "base64url, 32 bytes",
      "deviceDescription": "string",
      "createdAt": "2026-12-08T10:00:00Z",
      "expiresAt": "2026-12-08T10:02:00Z"
    }
  ]
}
```

Return only requests that are pending (not accepted, not cancelled, not answered), not expired, and whose `emailHashed`
matches the account of the token. Sort by `createdAt`, oldest first. The list carries no public key, because the
approver's key is sent only when it accepts.

### 6. Accept a request (Bearer token)

`POST /device-approval/requests/{requestId}/accept`

```json
{ "approverPublicKey": "base64url, 32 bytes, pubA" }
```

Response `204`. Stores pubA and marks the request accepted. Only one accept per request: a second accept, from any
approver, is `409 conflict`. Only the account the request belongs to may accept it. Anything else is `404 not-found`.
An expired or cancelled request is `410 expired`.

### 7. Watch for the reveal (Bearer token, approver side)

`GET /device-approval/requests/{requestId}/accepted`

Response `200`, one of:

```json
{ "state": "waiting" }
{ "state": "revealed", "requesterPublicKey": "base64url, 32 bytes, pubR" }
{ "state": "cancelled" }
{ "state": "expired" }
```

Only the account that accepted the request may call this. Anything else is `404 not-found`.

### 8. Approve (Bearer token)

`POST /device-approval/requests/{requestId}/approve`

The body is the sealed payload, as the app sends it:

```json
{ "approverPublicKey": "base64url, 32 bytes, pubA", "iv": "base64url, 12 bytes", "ciphertext": "base64url" }
```

Response `204`. Valid only when the request is accepted and revealed, by the account that accepted it. The relay
stores the object with the request, and marks it approved. It must refuse an approval before reveal with
`409 conflict`, and an approval for an expired request with `410 expired`. The relay must not look inside
`ciphertext`. Check only the base64url shape and the size (at most 4 KiB decoded). The requester checks that the
sealed `approverPublicKey` is the one it accepted.

### 9. Deny (Bearer token)

`POST /device-approval/requests/{requestId}/deny`

Response `204`. Marks the request denied, from any state before approved. Approved is `409 conflict`. Same account
rules as the other approver endpoints.

## Error codes

Every error response has the body `{"error": "<code>"}`. The app maps the codes to `DeviceApprovalException`:

| HTTP | `error` | Meaning | App code |
|---|---|---|---|
| 400 | `invalid` | Malformed JSON, field size or base64url shape | `corrupt` |
| 400 | `commitment-mismatch` | Revealed key does not match the commitment | `commitment-mismatch` |
| 401 | `unauthenticated` | Missing or invalid Bearer token | `error` |
| 404 | `not-found` | Unknown request, wrong poll secret, or not this account's request | `not-found` |
| 409 | `conflict` | Second accept, reveal or approve out of order, or denied then approved | `conflict` |
| 410 | `expired` | Request expired or cancelled | `expired` |
| 429 | `rate-limited` | Too many requests. Send `Retry-After` in seconds | `rate-limited` |
| 5xx | any | Server failure | `error` |
| n/a | n/a | No connection or timeout | `network` (retried by the app) |

The app also raises `denied`, `wrong-user`, `cancelled`, `code-mismatch` and `disabled` itself, from poll states and
its own checks. The relay never sends those as errors.

## Storage

- One item per request, keyed by `requestId`, with a TTL of 2 minutes plus a grace period (for example 10 minutes), so
  late polls get `expired` rather than `not-found`.
- Fields: `emailHashed`, `commitment`, `pollTokenHash`, `deviceDescription`, `state`, `approverPublicKey`,
  `requesterPublicKey`, the sealed object, and the timestamps.
- Index by account (`emailHashed`, or the account id the token resolves to) for the pending list.
- Store only `SHA-256(pollSecret)`, never the secret itself.
- Delete the ciphertext once a successful poll has returned it, and on expiry, cancel or deny. Keep the state, so a
  repeated poll still answers `expired`, `denied` or `cancelled` correctly. A poll for an approved request whose
  response was lost is answered `not-found` once the ciphertext is gone. The app then fails the attempt and the user
  types the master password. This is accepted.
- Keys and device descriptions are not secret, but do not log them with account data.

## Rate limits

- At most 3 open requests per account (pending or accepted). A fourth create for the account returns `429`.
- Creates per client IP: for example 10 per hour. Creates per `emailHashed`: for example 5 per hour. Both return `429`.
  The per-`emailHashed` limit still returns `201` for unknown accounts, so the limit does not reveal them.
- Polls per request: at most one per second. The app polls every 2 seconds, so about 60 polls per request.
- Bearer-token endpoints: the normal service limits apply.

The numbers are starting points for the backend team to tune against real use.

## Push notifications

Optional, and out of scope for this version. When added, a push may tell the approver that a request is waiting. It
must not carry the requester's commitment, any key, the code, or any credential.

## What the app does with each response

- Create: shows "Open Kee Vault on your phone and choose Approve a sign-in", with no code yet. A `429` shows "too many
  requests, try again later". Any other failure falls back to the master password.
- Poll: `pending` keeps polling every 2 seconds. `accepted` gives the app pubA. It then reveals pubR (once), computes
  the code `SAS(requestId, pubR, pubA)` and shows it with "Type this code into your phone". `approved` checks that the
  sealed `approverPublicKey` equals the pubA it accepted, opens the payload, checks that its user id and `emailHashed`
  match the account it expected (otherwise `wrong-user`), and unlocks. `denied` and `expired` end the attempt. `network`
  is retried until `expiresAt` passes. Any other error ends the attempt.
- Cancel: best effort. The app does not wait for the answer.
- Pending list: each request is shown with its device description and time. The app shows no code yet, and skips
  requests past `expiresAt`.
- Accept: the app creates its key pair, calls accept, and then waits (polls `accepted`) for the reveal. It then shows
  the code it computes and asks the user to type the code from the other screen. A wrong code sends nothing. After
  three wrong codes the app denies the request. A commitment mismatch is refused, and the app denies the request.
- Approve: the app seals the payload with its own key pair and posts the sealed object. A `409` or `410` shows "this
  request is no longer valid".
- Deny: the app sends the deny and removes the request from its list.
