// KeePassRPC interop vectors, client (TypeScript) side.
//
// Runs the browser-addon's REAL code: kprpcClient (setup/SRP/key challenge/encrypt/decrypt
// methods, called on a real instance), SRPc, utils and FeatureFlags. Only the browser
// environment is faked: crypto.getRandomValues (fixed bytes, see RNG below), the websocket
// manager (captures the exact JSON string the extension would send), the config/store and
// the account/session managers (see bundle.mjs), and $STR (the real en/messages.json text).
//
// Modes (run through tool/kprpc_vectors/run.sh):
//   inputs <out.json>                          deterministic random inputs (SHA-256 labelled streams)
//   search                                     prints seed candidates with a leading zero nibble
//   client <inputs.json> <server1.json> <out>  TS client flows -> client values and wire messages
//   finalize <inputs> <server1> <client> <csharp> <out.json> <out.dart>
//                                              re-runs the TS flows against C# output, checks TS
//                                              acceptance, independent node:crypto checks, writes files
import { createDecipheriv, createHash } from "node:crypto";
import { readFileSync, writeFileSync } from "node:fs";
// "addon/" is the browser-addon checkout (bundle.mjs resolves it from $BROWSER_ADDON)
import { kprpcClient } from "addon/src/background/kprpcClient";
import { utils } from "addon/src/common/utils";
import { FeatureFlags } from "addon/src/common/FeatureFlags";
import enMessages from "addon/_locales/en/messages.json";
const N_HEX = "d4c7f8a2b32c11b8fba9581ec4ba4f1b04215642ef7355e37c0fc0443ef756ea2c6b8eeb755a1c723027663caa265ef785b8ff6a9b35227a52d86633dbdfca43";
const K_HEX = "b7867f1299da8cc24ab93e08986ebc4d6a478ad0";
const N = BigInt("0x" + N_HEX);
const G = 2n;
const KC = BigInt("0x" + K_HEX);
const B32 = "ybndrfg8ejkmcpqxot1vwisza345h769";

const g: any = globalThis;
g.self = globalThis;
g.$STR = (key: string) => {
    if (!enMessages[key]) throw new Error("missing en message " + key);
    return enMessages[key].message;
};

// $STRF is only reached by the extension's logging when it reacts to an error envelope (tsReaction); its text is not
// stored in the vectors, so a plain substitution of $1, $2 ... is enough.
g.$STRF = (key: string, subs: any[] = []) => {
    if (!enMessages[key]) throw new Error("missing en message " + key);
    return String(enMessages[key].message).replace(/\$(\d)/g, (m: string, i: string) => String(subs[Number(i) - 1] ?? m));
};

// ---------------------------------------------------------------- injected randomness
type Draw = { label: string; bytes: Uint8Array };
let pending: Draw[] = [];
let drawLog: { label: string; hex: string }[] = [];
const nativeCrypto = globalThis.crypto;
Object.defineProperty(globalThis, "crypto", {
    configurable: true,
    writable: true,
    value: {
        subtle: nativeCrypto.subtle,
        getRandomValues(arr: any) {
            const d = pending.shift();
            if (!d) throw new Error("unexpected getRandomValues call: no injected bytes left");
            const view = new Uint8Array(arr.buffer, arr.byteOffset, arr.byteLength);
            if (view.length !== d.bytes.length) {
                throw new Error(`draw ${d.label}: asked for ${view.length} bytes, injected ${d.bytes.length}`);
            }
            view.set(d.bytes);
            drawLog.push({ label: d.label, hex: toHex(d.bytes) });
            return arr;
        }
    }
});

function det(label: string, n = 32): Uint8Array {
    const out = new Uint8Array(n);
    let off = 0;
    for (let counter = 0; off < n; counter++) {
        const h = createHash("sha256").update(`kprpc-vectors/v1/${label}/${counter}`).digest();
        const take = Math.min(h.length, n - off);
        out.set(h.subarray(0, take), off);
        off += take;
    }
    return out;
}

function toHex(u8: Uint8Array): string {
    return Buffer.from(u8).toString("hex");
}

function hexBig(hex: string): bigint {
    return BigInt("0x" + hex);
}

// ---------------------------------------------------------------- cases
// aLabel / ccLabel values marked "search" were chosen by `search` mode (see README).
const SRP_CASES = [
    { id: "srp-1", I: "7f0c2a3e-1d4b-4c8e-9a61-2b5f0e7d9c01", typedFrom: "srp-1", aLabel: "srp-1/client.a" },
    { id: "srp-2", I: "7f0c2a3e-1d4b-4c8e-9a61-2b5f0e7d9c02", typedFrom: "srp-2", aLabel: "srp-2/client.a" },
    // search: A.toString(16) has an odd number of hex digits (leading zero nibble)
    { id: "srp-3-leading-zero-A", I: "7f0c2a3e-1d4b-4c8e-9a61-2b5f0e7d9c03", typedFrom: "srp-3-leading-zero-A", aLabel: "srp-3/client.a/cand4" },
    // search: the server S.toString(16) has an odd number of hex digits (leading zero nibble)
    { id: "srp-4-leading-zero-S", I: "7f0c2a3e-1d4b-4c8e-9a61-2b5f0e7d9c04", typedFrom: "srp-4-leading-zero-S", aLabel: "srp-4/client.a/cand14" },
    // negative: the client types the password of srp-2 instead of its own
    { id: "srp-5-wrong-password", I: "7f0c2a3e-1d4b-4c8e-9a61-2b5f0e7d9c05", typedFrom: "srp-2", aLabel: "srp-5/client.a" }
];

const KCR_CASES = [
    { id: "kcr-1", srp: "srp-1", ccLabel: "kcr-1/client.cc", wrongKeyFrom: null },
    // search: client cc starts with 0x00 0x0X, so cc.toString(16) drops two leading zeros (odd length)
    { id: "kcr-2-leading-zero-cc", srp: "srp-3-leading-zero-A", ccLabel: "kcr-2/client.cc/cand655", wrongKeyFrom: null },
    // negative: the client answers with the key of srp-2 (not the stored key of srp-1)
    { id: "kcr-3-wrong-key", srp: "srp-1", ccLabel: "kcr-3/client.cc", wrongKeyFrom: "srp-2" }
];

const ENC_CASES = [
    {
        id: "enc-1-short",
        srp: "srp-1",
        ivLabel: "enc-1/client.iv",
        plaintext: JSON.stringify({ id: 1, method: "AllDatabases", params: [false] }),
        reply: JSON.stringify({ id: 1, result: [{ name: "Kee Vault", root: "/" }] }),
        serverIvLabel: "enc-1/server.iv"
    },
    {
        id: "enc-2-multi-block",
        srp: "srp-1",
        ivLabel: "enc-2/client.iv",
        plaintext: JSON.stringify({
            id: 2,
            method: "FindEntries",
            params: [["https://example.com/login", "https://login.example.org/"], false, "", "", "", ""]
        }),
        reply: JSON.stringify({ id: 2, result: [] }).padEnd(120, " "),
        serverIvLabel: "enc-2/server.iv"
    },
    {
        id: "enc-3-unicode",
        srp: "srp-1",
        ivLabel: "enc-3/client.iv",
        plaintext: JSON.stringify({
            id: 3,
            method: "AddEntry",
            params: [{ title: "Café – 日本語 🔑", note: "é 😀" }]
        }),
        reply: JSON.stringify({ id: 3, result: "ü中🚀" }),
        serverIvLabel: "enc-3/server.iv"
    },
    {
        // exactly one AES block of plaintext, so PKCS#7 adds a full extra block
        id: "enc-4-exact-block",
        srp: "srp-3-leading-zero-A",
        ivLabel: "enc-4/client.iv",
        plaintext: "0123456789abcdef",
        reply: "fedcba9876543210",
        serverIvLabel: "enc-4/server.iv"
    }
];

// ---------------------------------------------------------------- helpers
async function waitFor(pred: () => boolean, ms = 3000) {
    const t0 = Date.now();
    while (!pred()) {
        if (Date.now() - t0 > ms) return false;
        await new Promise(r => setTimeout(r, 1));
    }
    return true;
}

function newClient(I: string, sent: string[], store: any = { updateLatestConnectionError() {} }) {
    const cli: any = new kprpcClient(store as any);
    cli.websocketSessionManager = {
        sendMessage: (m: string) => sent.push(m),
        closeSession() {
            cli.closeCount = (cli.closeCount || 0) + 1;
        },
        isActive: () => false,
        startup() {}
    };
    cli.eventSessionManager = { isActive: () => false, closeSession() {}, sendMessage() {} };
    cli.getUsername = () => I;
    cli.getSecurityLevel = () => 2;
    cli.getStoredKey = () => null;
    cli.setStoredKey = () => {};
    cli.removeStoredKey = () => {};
    cli.showConnectionMessage = () => {};
    cli.onConnectStartup = () => {
        cli.connectStarted = (cli.connectStarted || 0) + 1;
    };
    return cli;
}

async function decryptTs(K: string, container: any): Promise<string | null> {
    const cli = newClient("decrypt", []);
    cli.secretKey = K;
    let out: string | undefined;
    cli.decrypt(container, (p: string) => (out = p));
    const ok = await waitFor(() => out !== undefined, 2000);
    return ok ? out : null;
}

// Independent check of the AES-CBC + HMAC container with node:crypto (not the extension's code).
function nodeCheckContainer(K: string, container: any, expectedPlain: string) {
    const key = Buffer.from(K, "hex");
    const iv = Buffer.from(container.iv, "base64");
    const ct = Buffer.from(container.message, "base64");
    const hmacKey = createHash("sha1").update(key).digest();
    const hmac = createHash("sha1").update(Buffer.concat([hmacKey, ct, iv])).digest("base64");
    const d = createDecipheriv("aes-256-cbc", key, iv);
    const plain = Buffer.concat([d.update(ct), d.final()]).toString("utf8");
    return { hmacOk: hmac === container.hmac, plainOk: plain === expectedPlain, ivLength: iv.length, ctLength: ct.length };
}

// What the extension's real receive() does with a server envelope: which connection error it records and whether it
// closes the session. Used for the error envelopes of the pairing failures (see finalize).
function tsReaction(wire: string) {
    const errors: string[] = [];
    const cli = newClient("reaction", [], { updateLatestConnectionError: (e: string) => errors.push(e) });
    cli.removeStoredKey = () => {};
    cli.receive(JSON.parse(wire), cli.websocketSessionManager);
    return { connectionErrors: errors, sessionClosed: (cli.closeCount || 0) > 0 };
}

// ---------------------------------------------------------------- SRP client flow (real code)
async function srpClient(c: any, server: any, selfConfirm: boolean) {
    const aBytes = det(c.aLabel);
    pending = [{ label: `${c.id}/client.a`, bytes: aBytes }];
    drawLog = [];
    const sent: string[] = [];
    const cli = newClient(c.I, sent);

    cli.setupWebsocketSession();
    if (!(await waitFor(() => sent.length >= 1))) throw new Error(`${c.id}: no identifyToServer`);
    const identifyToServer = sent[0];

    const serverIdentify = JSON.parse(server.srp[c.id].wire.identifyToClient);
    const typed = server.srp[c.typedFrom].password;
    cli.identifyToClient(typed, serverIdentify.srp.s, serverIdentify.srp.B);
    if (!(await waitFor(() => sent.length >= 2))) throw new Error(`${c.id}: no proofToServer`);
    const proofToServer = sent[1];
    if (pending.length) throw new Error(`${c.id}: unused injected bytes`);

    const srpc = cli.srpClientInternals;
    const Astr: string = srpc.Astr;
    const Bstr: string = serverIdentify.srp.B;
    const s: string = serverIdentify.srp.s;
    let K: string | null = null;
    if (selfConfirm) {
        // Client-only shortcut to obtain K before the server answers: the server's M2 is
        // replaced by the client's own M2. finalize repeats this flow with the C# M2 and the real
        // proofToClient path, which is what checks M2 and K against C#.
        srpc.confirmAuthentication(srpc.M2);
        K = await srpc.key();
    }
    return {
        cli,
        srpc,
        identifyToServer,
        proofToServer,
        draws: [...drawLog],
        typed,
        Astr,
        Bstr,
        s,
        K,
        a: srpc.a as bigint,
        S: srpc.S as bigint,
        M: srpc.M as string,
        M2: srpc.M2 as string
    };
}

async function srpDerived(c: any, server: any, run: any) {
    // x and u are not stored by SRPc, so they are recomputed with the extension's own hash helper.
    const x = hexBig(await utils.hash(run.s + run.typed));
    const u = hexBig(await utils.hash(run.Astr + run.Bstr));
    return { x: x.toString(16), u: u.toString(16) };
}

// ---------------------------------------------------------------- KCR client flow (real code)
// The extension's own first message on a reconnect (stored key present): setupWebsocketSession sends
// {protocol:"setup", key:{username, securityLevel}, ...}. Captured by calling the real method.
function keyStep1Client(I: string, K: string) {
    const sent: string[] = [];
    const cli = newClient(I, sent);
    cli.getStoredKey = () => K;
    cli.setupWebsocketSession();
    return sent[0];
}

async function kcrStep2(c: any, server: any, K: string, cliOut?: any) {
    const sent: string[] = [];
    const cli = newClient("kcr", sent);
    const useKey = c.wrongKeyFrom ? cliOut.wrongK : K;
    cli.getStoredKey = () => useKey;
    pending = [{ label: `${c.id}/client.cc`, bytes: det(c.ccLabel) }];
    drawLog = [];
    const step1 = server.kcr[c.id].wire.step1;
    cli.keyChallengeResponse1(JSON.parse(step1));
    if (!(await waitFor(() => sent.length >= 1))) throw new Error(`${c.id}: no key step 2`);
    if (pending.length) throw new Error(`${c.id}: unused injected bytes`);
    return { cli, step2: sent[0], draws: [...drawLog], cc: cli.keyChallengeParams.cc as string };
}

// ---------------------------------------------------------------- encryption client flow (real code)
async function encryptClient(e: any, K: string) {
    pending = [{ label: e.ivLabel, bytes: det(e.ivLabel, 16) }];
    drawLog = [];
    const sent: string[] = [];
    const cli = newClient("enc", sent);
    cli.secretKey = K;
    cli.encrypt(e.plaintext, (container: any) => cli.sendJSONRPCEncrypted(container));
    if (!(await waitFor(() => sent.length >= 1))) throw new Error(`${e.id}: no encrypted message`);
    if (pending.length) throw new Error(`${e.id}: unused injected bytes`);
    const wire = sent[0];
    return { wire, container: JSON.parse(wire).jsonrpc, draws: [...drawLog] };
}

// ---------------------------------------------------------------- modes
function modeInputs(out: string) {
    const srp: any = {};
    for (const c of SRP_CASES) {
        srp[c.id] = {
            pw4: toHex(det(`${c.id}/pw`, 4)),
            s32: toHex(det(`${c.id}/s`)),
            b32: toHex(det(`${c.id}/b`))
        };
    }
    const kcr: any = {};
    for (const c of KCR_CASES) kcr[c.id] = { sc32: toHex(det(`${c.id}/sc`)) };
    const enc: any = {};
    for (const e of ENC_CASES) enc[e.id] = { replyPlaintext: e.reply, serverIv16: toHex(det(e.serverIvLabel, 16)) };
    writeFileSync(out, JSON.stringify({ srp, kcr, enc }, null, 2) + "\n");
    console.log("inputs written:", out);
}

// Mirror of the server's password encoding, used only by `search` to pick seeds.
function typeable(pw4: Uint8Array): string {
    let v = (pw4[0] | (pw4[1] << 8) | (pw4[2] << 16) | (pw4[3] << 24)) >>> 0;
    if (v === 0) return B32[0];
    let r = "";
    while (v > 0) {
        r = B32[v % 32] + r;
        v = Math.floor(v / 32);
    }
    return r;
}
function modPow(b: bigint, e: bigint, m: bigint): bigint {
    let r = 1n;
    b %= m;
    while (e > 0n) {
        if (e & 1n) r = (r * b) % m;
        e >>= 1n;
        b = (b * b) % m;
    }
    return r;
}
function modeSearch() {
    const sha = (s: string) => createHash("sha256").update(s, "utf8").digest("hex");
    // srp-3: A with odd hex length (client only)
    for (let i = 0; i < 64; i++) {
        const a = hexBig(toHex(det(`srp-3/client.a/cand${i}`)));
        const A = modPow(G, a, N).toString(16).toUpperCase();
        if (A.length % 2 === 1) {
            console.log(`srp-3 aLabel srp-3/client.a/cand${i}: A has ${A.length} hex digits`);
            break;
        }
    }
    // srp-4: server S with odd hex length, for the server inputs of srp-4
    const id = "srp-4-leading-zero-S";
    const pw = typeable(det(`${id}/pw`, 4));
    const sDec = hexBig(toHex(det(`${id}/s`))).toString();
    const b = hexBig(toHex(det(`${id}/b`)));
    const x = hexBig(sha(sDec + pw));
    const v = modPow(G, x, N);
    const B = KC * v + modPow(G, b, N);
    const Bstr = B.toString(16).toUpperCase();
    for (let i = 0; i < 64; i++) {
        const a = hexBig(toHex(det(`srp-4/client.a/cand${i}`)));
        const Astr = modPow(G, a, N).toString(16).toUpperCase();
        const u = hexBig(sha(Astr + Bstr));
        const S = modPow(B - KC * modPow(G, x, N), a + u * x, N);
        if (S.toString(16).length % 2 === 1) {
            console.log(`srp-4 aLabel srp-4/client.a/cand${i}: S has ${S.toString(16).length} hex digits`);
            break;
        }
    }
    // kcr-2: client cc whose toString(16) has odd length (bytes 00 0X)
    for (let i = 0; i < 100000; i++) {
        const cc = det(`kcr-2/client.cc/cand${i}`);
        if (cc[0] === 0 && cc[1] < 0x10) {
            console.log(`kcr-2 ccLabel kcr-2/client.cc/cand${i}: cc has ${hexBig(toHex(cc)).toString(16).length} hex digits`);
            break;
        }
    }
}

async function modeClient(inputsPath: string, serverPath: string, out: string) {
    const server = JSON.parse(readFileSync(serverPath, "utf8"));
    const result: any = { srp: {}, kcr: {}, enc: {} };

    const runs: any = {};
    for (const c of SRP_CASES) {
        const run = await srpClient(c, server, true);
        runs[c.id] = run;
        result.srp[c.id] = {
            identifyToServer: run.identifyToServer,
            proofToServer: run.proofToServer,
            draws: run.draws,
            typed: run.typed,
            Astr: run.Astr,
            a: run.a.toString(16),
            S: run.S.toString(16).toUpperCase(),
            M: run.M,
            M2: run.M2,
            K: run.K,
            ...(await srpDerived(c, server, run))
        };
    }
    // K for the wrong-key KCR case comes from srp-2
    const wrongK = runs["srp-2"].K;
    for (const c of KCR_CASES) {
        const K = runs[c.srp].K;
        const k2 = await kcrStep2(c, server, K, { wrongK });
        result.kcr[c.id] = {
            srp: c.srp,
            wrongKeyFrom: c.wrongKeyFrom,
            username: runs[c.srp].cli.getUsername(),
            keyStep1: keyStep1Client(runs[c.srp].cli.getUsername(), K),
            K,
            storedKeyUsedByClient: c.wrongKeyFrom ? wrongK : K,
            cc: k2.cc,
            step2: k2.step2,
            draws: k2.draws
        };
    }
    for (const e of ENC_CASES) {
        const K = runs[e.srp].K;
        const enc = await encryptClient(e, K);
        result.enc[e.id] = { srp: e.srp, K, plaintext: e.plaintext, wire: enc.wire, container: enc.container, draws: enc.draws };
    }
    void inputsPath;
    writeFileSync(out, JSON.stringify(result, null, 2) + "\n");
    console.log("client vectors written:", out);
}

async function modeFinalize(args: string[]) {
    const [inputsPath, serverPath, clientPath, csPath, outJson, outDart] = args;
    const server = JSON.parse(readFileSync(serverPath, "utf8"));
    const client = JSON.parse(readFileSync(clientPath, "utf8"));
    const cs = JSON.parse(readFileSync(csPath, "utf8"));
    const inputs = JSON.parse(readFileSync(inputsPath, "utf8"));
    const probe: any = newClient("probe", []);
    const tsClientVersion = probe.clientVersion;
    const tsVersionInt = utils.versionAsInt(tsClientVersion);
    const checks: { name: string; ok: boolean }[] = [];
    const check = (name: string, ok: boolean) => checks.push({ name, ok: !!ok });

    const srpOut: any[] = [];
    const runs: any = {};
    const finalK: any = {};
    for (const c of SRP_CASES) {
        const run = await srpClient(c, server, false);
        runs[c.id] = run;
        const ts = client.srp[c.id];
        const csv = cs.srp[c.id];
        check(`${c.id}: client wire proofToServer reproduced`, run.proofToServer === ts.proofToServer);
        check(`${c.id}: client wire identifyToServer reproduced`, run.identifyToServer === ts.identifyToServer);
        check(`${c.id}: C# accepted/rejected TS proof as expected`, csv.authenticated === (c.id !== "srp-5-wrong-password"));
        if (c.id === "srp-5-wrong-password") {
            check(`${c.id}: C# returns AUTH_FAILED for wrong proof`, csv.proofErrorCode === 8);
            check(`${c.id}: C# closes the socket after the AUTH_FAILED reply`, csv.proofSocketClosed === true);
            srpOut.push({ id: c.id, rejectedByCsharp: csv.proofWire, socketClosedByCsharp: csv.proofSocketClosed });
            continue;
        }
        // real TS proofToClient with the C# M2
        await run.cli.proofToClient(JSON.parse(csv.proofToClient));
        const tsAuthenticated = run.srpc.authenticated === true;
        check(`${c.id}: TS proofToClient accepts C# M2`, tsAuthenticated);
        const K = tsAuthenticated ? await run.srpc.key() : null;
        finalK[c.id] = K;
        if (!K) {
            check(`${c.id}: session key available (proof accepted)`, false);
            srpOut.push({ id: c.id, K: null, tsAuthenticated });
            continue;
        }
        check(`${c.id}: TS K equals client-run K`, K === ts.K);
        check(`${c.id}: C# K equals TS K`, csv.K.toLowerCase() === K);
        check(`${c.id}: C# M equals TS M`, csv.M.toLowerCase() === ts.M);
        check(`${c.id}: C# M2 equals TS M2`, csv.M2.toLowerCase() === ts.M2);
        check(`${c.id}: C# S equals TS S`, csv.S.toUpperCase() === ts.S.toUpperCase());
        check(`${c.id}: C# u equals TS u`, csv.u.toLowerCase() === ts.u.toLowerCase());
        check(`${c.id}: C# x equals TS x`, csv.x.toLowerCase() === ts.x.toLowerCase());
        check(`${c.id}: C# A equals TS A`, csv.A.toUpperCase() === ts.Astr.toUpperCase());
        srpOut.push({ id: c.id, K, tsAuthenticated });
    }

    const kcrOut: any[] = [];
    for (const c of KCR_CASES) {
        const ts = client.kcr[c.id];
        const csv = cs.kcr[c.id];
        const K = finalK[c.srp];
        if (!K) {
            check(`${c.id}: session key available for KCR`, false);
            continue;
        }
        const k2 = await kcrStep2(c, server, K, { wrongK: finalK["srp-2"] });
        check(`${c.id}: client step-2 wire reproduced`, k2.step2 === ts.step2);
        if (c.wrongKeyFrom) {
            check(`${c.id}: C# rejects the wrong-key challenge response`, csv.authorised === false);
            check(`${c.id}: C# error code AUTH_FAILED`, csv.errorCode === 8);
            check(`${c.id}: C# does not close the socket for a wrong key response`, csv.errorSocketClosed === false);
            kcrOut.push({ id: c.id, rejectedByCsharp: csv.errorWire });
            continue;
        }
        check(`${c.id}: C# cr equals TS cr`, csv.cr.toLowerCase() === JSON.parse(ts.step2).key.cr);
        check(`${c.id}: C# authorised`, csv.authorised === true);
        // TS keyChallengeResponse2 on the C# sr message
        const before = k2.cli.connectStarted || 0;
        k2.cli.keyChallengeResponse2(JSON.parse(csv.step3));
        await waitFor(() => (k2.cli.connectStarted || 0) > before || (k2.cli.closeCount || 0) > 0, 1000);
        const accepted = (k2.cli.connectStarted || 0) > before;
        check(`${c.id}: TS keyChallengeResponse2 accepts C# sr`, accepted);
        kcrOut.push({ id: c.id, sr: csv.sr, accepted });
    }

    const encOut: any = {};
    for (const e of ENC_CASES) {
        const ts = client.enc[e.id];
        const K = finalK[e.srp];
        if (!K) {
            check(`${e.id}: session key available for encryption`, false);
            continue;
        }
        const serverMirror = cs.enc[e.id].mirror;
        const serverReal = cs.enc[e.id].real;
        // C# decrypts the TS container (checked in verify), node:crypto checks the TS container
        const nodeTs = nodeCheckContainer(K, ts.container, e.plaintext);
        check(`${e.id}: finalize K equals client-run K for encryption`, K === ts.K);
        check(`${e.id}: node:crypto HMAC matches TS hmac`, nodeTs.hmacOk);
        check(`${e.id}: node:crypto AES-CBC decrypts TS message`, nodeTs.plainOk);
        check(`${e.id}: C# decrypts TS message`, cs.enc[e.id].csDecryptsTs === e.plaintext);
        const tsDecMirror = await decryptTs(K, serverMirror.container);
        check(`${e.id}: TS decrypts C# deterministic reply`, tsDecMirror === e.reply);
        const nodeMirror = nodeCheckContainer(K, serverMirror.container, e.reply);
        check(`${e.id}: node:crypto checks C# deterministic reply`, nodeMirror.hmacOk && nodeMirror.plainOk);
        const tsDecReal = await decryptTs(K, serverReal.container);
        check(`${e.id}: TS decrypts C# real Encrypt output (random IV)`, tsDecReal === e.reply);
        const keyBytes = Buffer.from(K, "hex");
        const hmacKey = createHash("sha1").update(keyBytes).digest("hex");
        const ctBytes = Buffer.from(ts.container.message, "base64");
        const ivBytes = Buffer.from(ts.container.iv, "base64");
        encOut[e.id] = {
            id: e.id,
            srp: e.srp,
            key: { K, aesKeyBytesHex: K, aesKeyLengthBytes: keyBytes.length, hmacKeyHex: hmacKey, hmacKeyDerivation: "SHA-1 of the 32 raw key bytes (node:crypto)" },
            plaintext: e.plaintext,
            plaintextUtf8Hex: Buffer.from(e.plaintext, "utf8").toString("hex"),
            plaintextBytes: Buffer.byteLength(e.plaintext, "utf8"),
            clientToServer: {
                wire: ts.wire,
                container: ts.container,
                ivHex: ivBytes.toString("hex"),
                ciphertextHex: ctBytes.toString("hex"),
                ciphertextBlocks: ctBytes.length / 16,
                hmacInput: "SHA-1(hmacKey || ciphertext || iv) over the raw bytes; hmac = base64",
                draws: ts.draws
            },
            serverToClientDeterministic: {
                plaintext: e.reply,
                plaintextUtf8Hex: Buffer.from(e.reply, "utf8").toString("hex"),
                container: serverMirror.container,
                wire: serverMirror.wire,
                serverIvHex: cs.enc[e.id].serverIv,
                note: "C# mirror of Encrypt with the IV injected (see README)"
            },
            serverToClientRealEncrypt: {
                decryptedByTs: tsDecReal === e.reply,
                note: "real KeePassRPCClientConnection.Encrypt (IV drawn inside RijndaelManaged, so random per run). Its output is decrypted by the TS decrypt at generation time; the container is not stored so this file is byte-stable across runs."
            }
        };
    }

    // ---- error envelopes: socket closing, and the pairing failure envelopes against an independent model
    const envelopes: any[] = cs.errorEnvelopes;
    const envelope = (id: string) => {
        const e = envelopes.find((x: any) => x.id === id);
        if (!e) throw new Error("missing error envelope " + id);
        return e;
    };
    const csFeatures: string[] = cs.featuresOffered;
    const sameList = (a: any[], b: any[]) => a.length === b.length && a.every((v, i) => v === b[i]);
    const srp1IdentifyWire = JSON.parse(server.srp["srp-1"].wire.identifyToClient);
    check(`features: C# featuresOffered equals the features of the identifyToClient wire`, sameList(csFeatures, srp1IdentifyWire.features));
    check(`version: protocol version equals [build, minor, major, 0] of the plugin version`, (() => {
        const [major, minor, build] = String(cs.version.csharpPluginVersion).split(".").map(Number);
        return cs.version.csharp === (build | (minor << 8) | (major << 16));
    })());
    for (const e of envelopes) {
        const executed = String(e.source).startsWith("executed");
        check(`${e.id}: socketClosed is recorded exactly for executed envelopes`, executed === (typeof e.socketClosed === "boolean"));
    }
    const closing = ["auth-failed-srp-proof", "auth-failed-pairing-throttled", "auth-failed-pairing-throttled-doubled-cooldown",
        "auth-expired-pairing-timeout", "auth-expired-late-proof", "auth-failed-proof-without-handshake",
        // refusals after which the server has no further use for the connection
        "auth-client-security-level-too-low", "auth-failed-stored-key-missing"];
    for (const e of envelopes) {
        if (String(e.source).startsWith("executed")) {
            check(`${e.id}: socket closed by the server exactly for the pairing failures and the two refusals`, e.socketClosed === closing.includes(e.id));
        }
    }
    // the TS model of the throttle: after n allowed attempts, the next one waits min(max, initial * 2^(n - free)) from the last
    for (const id of ["auth-failed-pairing-throttled", "auth-failed-pairing-throttled-doubled-cooldown"]) {
        const e = envelope(id);
        const wire = JSON.parse(e.wire);
        const sc = e.scenario;
        const n: number = sc.allowedAttemptsAtMs.length;
        const last: number = sc.allowedAttemptsAtMs[n - 1];
        const cooldown = Math.min(sc.throttle.maxCooldownMs, sc.throttle.initialCooldownMs * 2 ** Math.max(0, n - sc.throttle.freeAttempts));
        const remainingMs = cooldown - (sc.identifyAtMs - last);
        const seconds = Math.max(1, Math.ceil(remainingMs / 1000));
        check(`${id}: C# retry-after equals the independent model`, sc.retryAfterMs === remainingMs);
        check(`${id}: AUTH_FAILED with the rounded-up wait`, e.codeName === "AUTH_FAILED" &&
            sameList(e.messageParams, [`Too many unsuccessful pairing attempts. Try again in ${seconds} seconds.`]));
        check(`${id}: stage identifyToClient with the features offered`, wire.protocol === "setup" && wire.srp.stage === "identifyToClient" &&
            sameList(wire.features, csFeatures) && wire.version === cs.version.csharp && wire.srp.B === undefined && wire.srp.s === undefined);
    }
    for (const [id, name, params] of [
        ["auth-expired-pairing-timeout", "AUTH_EXPIRED", null],
        ["auth-expired-late-proof", "AUTH_EXPIRED", null],
        ["auth-failed-proof-without-handshake", "AUTH_FAILED", ["Keys do not match"]]
    ] as [string, string, string[] | null][]) {
        const e = envelope(id);
        const wire = JSON.parse(e.wire);
        check(`${id}: ${name} at stage proofToClient with no features`, e.codeName === name && wire.protocol === "setup" &&
            wire.srp.stage === "proofToClient" && wire.features === undefined && wire.version === cs.version.csharp);
        check(`${id}: message parameters`, params === null ? e.messageParams == null : sameList(e.messageParams, params));
    }
    // the extension's own receive() treats each pairing failure as a failed or expired pairing and closes the session
    const reactions: any = {};
    for (const id of closing) {
        const e = envelope(id);
        const reaction = tsReaction(e.wire);
        reactions[id] = reaction;
        e.tsClientReaction = reaction;
        check(`${id}: extension records ${e.codeName} and closes the session`,
            sameList(reaction.connectionErrors, [e.codeName]) && reaction.sessionClosed);
    }

    const passed = checks.filter(c => c.ok).length;
    const failed = checks.filter(c => !c.ok);
    const final = {
        format: "kprpc-interop-vectors/1",
        generatedBy: {
            ...cs.generatedBy,
            ts: { repo: "browser-addon", branch: "feature/dtov2", commit: process.env.ADDON_COMMIT ?? null, node: process.version, runner: "esbuild bundle of tool/kprpc_vectors/gen_vectors.ts (esbuild from browser-addon node_modules), run with node" }
        },
        note: "Every value comes from running code: TS side = browser-addon real kprpcClient/SRPc/utils with injected RNG; C# side = the real KeePassRPC classes of generatedBy.csharp (see README for the few mirrored lines). Hex: lowercase unless the field name says otherwise.",
        constants: { N: N_HEX, g: "2", k: K_HEX, protocolVersion: { ts: tsVersionInt, csharp: cs.version.csharp, tsClientVersionArray: tsClientVersion } },
        featureFlagsOffered: FeatureFlags.offered,
        csharpFeaturesOffered: cs.featuresOffered,
        srpPairing: SRP_CASES.map(c => buildSrpVector(c, server, inputs, client, cs)),
        srpRejected: srpOut.filter((x: any) => x.rejectedByCsharp),
        keyChallengeResponse: KCR_CASES.map(c => buildKcrVector(c, server, inputs, client, cs)),
        messageEncryption: ENC_CASES.map(e => ({ ...encOut[e.id] })),
        version: { ...cs.version, tsVersionInt, tsClientVersionArray: tsClientVersion },
        errorEnvelopes: cs.errorEnvelopes,
        serverAcceptance: cs.serverAcceptance,
        checks: { passed, failed: failed.length, list: checks }
    };
    writeFileSync(outJson, JSON.stringify(final, null, 2) + "\n");
    const dart = `// GENERATED by tool/kprpc_vectors/run.sh from test/kprpc/vectors/srp_vectors.json. Do not edit.\n` +
        `// ignore_for_file: lines_longer_than_80_chars\n\n` +
        `/// KeePassRPC interop vectors (SRP pairing, key challenge-response, message encryption).\n` +
        `const String kprpcVectorsJson = r'''${JSON.stringify(final, null, 2)}''';\n`;
    if (dart.includes("'''", dart.indexOf("r'''") + 4) && dart.split("'''").length !== 3) throw new Error("triple quote in JSON");
    writeFileSync(outDart, dart);
    console.log(`checks: ${passed} passed, ${failed.length} failed`);
    for (const f of failed) console.log("FAILED:", f.name);
    if (failed.length) process.exit(1);
}

function buildSrpVector(c: any, server: any, inputs: any, client: any, cs: any) {
    // value fields are lowercase hex; "wire" keeps the exact text each side sent
    const L = (h: any) => (typeof h === "string" ? h.toLowerCase() : h);
    const sv = server.srp[c.id];
    const ts = client.srp[c.id];
    const csv = cs.srp[c.id];
    const A = L(ts.Astr);
    const S = L(ts.S);
    const hexOdd = (h: string) => h.length % 2 === 1;
    return {
        id: c.id,
        I: c.I,
        securityLevel: 2,
        password: {
            typed: ts.typed,
            generatedBy: "C# Utils.GetTypeablePassword(4 random bytes), Utils.cs (GetTypeablePassword / EncodeToBase32)",
            pw4: inputs.srp[c.id].pw4,
            rawUint32LE: parseInt(inputs.srp[c.id].pw4.match(/../g).reverse().join(""), 16) >>> 0
        },
        s: { decimal: sv.sDecimal, randomBytes: inputs.srp[c.id].s32, source: "C# CalculatePasswordHash: new BigInteger(32 random bytes).ToString()" },
        x: { hex: L(csv.x), formula: "BigInt(SHA-256(UTF-8(s + password)))" },
        v: { hex: L(sv.v), formula: "g^x mod N" },
        b: { hex: L(sv.b), randomBytes: inputs.srp[c.id].b32 },
        B: { hex: L(sv.B), length: sv.B.length, oddLength: hexOdd(sv.B), note: "unreduced: k*v + g^b, may exceed N; the string is hashed as sent" },
        a: { hex: L(ts.a), randomBytes: ts.draws[0].hex, note: "client a from 32 injected bytes" },
        draws: ts.draws,
        A: { hex: A, length: A.length, oddLength: hexOdd(A) },
        u: { hex: L(ts.u), formula: "BigInt(SHA-256(UTF-8(Astr + Bstr)))  -- Astr upper, Bstr exactly as sent" },
        S: { client: S, server: L(csv.S), length: S.length, oddLength: hexOdd(S) },
        M: { client: L(ts.M), server: L(csv.M), formula: "SHA-256(UTF-8(upper(A) + upper(B) + upper(S)))" },
        M2: { client: L(ts.M2), server: L(csv.M2), formula: "SHA-256(UTF-8(upper(A) + M(lower) + upper(S)))" },
        K: { hex: L(ts.K), formula: "SHA-256(UTF-8(upper(S)))", aesKeyBytes: "the 32 raw bytes of K (hex decode)" },
        leadingZeroNibble: { A: hexOdd(A), B: hexOdd(sv.B), S: hexOdd(S) },
        wire: {
            identifyToServer: ts.identifyToServer,
            identifyToClient: sv.wire.identifyToClient,
            proofToServer: ts.proofToServer,
            proofToClient: csv.proofToClient
        }
    };
}

function buildKcrVector(c: any, server: any, inputs: any, client: any, cs: any) {
    const kv = server.kcr[c.id] ?? {};
    const ts = client.kcr[c.id];
    const csv = cs.kcr[c.id];
    return {
        id: c.id,
        srpCase: c.srp,
        K: ts.K,
        storedKeyUsedByClient: ts.storedKeyUsedByClient,
        username: ts.username,
        sc: { decimal: kv.sc, randomBytes: kv.sc32 ?? inputs.kcr[c.id]?.sc32 },
        cc: { hex: ts.cc, draws: ts.draws, hexLength: ts.cc.length, oddLength: ts.cc.length % 2 === 1 },
        cr: { hex: JSON.parse(ts.step2).key.cr, formula: "lowercase hex of SHA-256(UTF-8('1' + K + sc + cc))" },
        sr: { hex: csv.sr ?? null, formula: "lowercase hex of SHA-256(UTF-8('0' + K + sc + cc))" },
        wire: { step1: kv.wire?.step1, step2: ts.step2, step3: csv.step3 ?? null }
    };
}

// ---------------------------------------------------------------- entry
const [mode, ...args] = process.argv.slice(2);
(async () => {
    if (mode === "inputs") modeInputs(args[0]);
    else if (mode === "search") modeSearch();
    else if (mode === "client") await modeClient(args[0], args[1], args[2]);
    else if (mode === "finalize") await modeFinalize(args);
    else throw new Error("unknown mode " + mode);
})().catch(e => {
    console.error(e);
    process.exit(1);
});

