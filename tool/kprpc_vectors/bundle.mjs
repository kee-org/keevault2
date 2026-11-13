// Bundles gen_vectors.ts with the browser-addon's own esbuild (from its node_modules; nothing is installed).
// The extension modules that touch browser APIs or extension state at import time are replaced by stubs;
// everything used by the vectors (kprpcClient's setup/SRP/key/encrypt/decrypt methods, SRPc, utils,
// FeatureFlags, Logger) is the real source. Usage: node bundle.mjs <entry.ts> <out.mjs>
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { existsSync } from "node:fs";
const ADDON = process.env.BROWSER_ADDON;
const require = createRequire(ADDON + "/package.json");
const esbuild = require("esbuild");

const stubs = {
    // kprpcClient imports these; the vectors never reach their code paths (see gen_vectors.ts)
    "./EventSession": `export class EventSessionManager { constructor(...a) { this.args = a; } isActive() { return false; } startup() {} closeSession() {} sendMessage() {} registerCallback() {} unregisterCallback() {} invokeCallback() {} }`,
    "./WebsocketSession": `export class WebsocketSessionManager { constructor(...a) { this.args = a; } isActive() { return false; } startup() {} closeSession() {} sendMessage() {} registerCallback() {} unregisterCallback() {} invokeCallback() {} }`,
    "./AccountManager": `export const accountManager = { featureEnabledMultiSessionTypes: true };`,
    "./KF": `export const kee = {};`,
    "~/store/BackgroundStore": `export default class BackgroundStore {}`,
    "../common/ConfigManager": `export const configManager = { current: {}, save() {} };`
};

const entry = process.argv[2];
const out = process.argv[3];

await esbuild.build({
    entryPoints: [entry],
    outfile: out,
    bundle: true,
    format: "esm",
    platform: "node",
    target: "node20",
    logLevel: "warning",
    plugins: [
        {
            name: "kprpc-vector-stubs",
            setup(build) {
                // "addon/..." -> the browser-addon checkout
                build.onResolve({ filter: /^addon\// }, args => {
                    const base = resolve(ADDON, args.path.slice("addon/".length));
                    const candidates = [base, ...[".ts", ".tsx", ".js", ".json"].map(e => base + e), resolve(base, "index.ts")];
                    const found = candidates.find(c => existsSync(c));
                    if (!found) throw new Error(`addon module not found: ${args.path} (BROWSER_ADDON=${ADDON})`);
                    return { path: found };
                });
                build.onResolve({ filter: /^(\.\/EventSession|\.\/WebsocketSession|\.\/AccountManager|\.\/KF|~\/store\/BackgroundStore|\.\.\/common\/ConfigManager)$/ }, args => {
                    // only the extension's background modules, not same-named files elsewhere
                    if (!args.importer.startsWith(ADDON + "/src/")) return undefined;
                    return { path: args.path, namespace: "kprpc-stub" };
                });
                build.onLoad({ filter: /.*/, namespace: "kprpc-stub" }, args => ({
                    contents: stubs[args.path],
                    loader: "js"
                }));
                // utils.ts imports the bare module "punycode/"; resolve it to the Node built-in
                build.onResolve({ filter: /^punycode\/$/ }, () => ({ path: "punycode", external: true }));
            }
        }
    ]
});
console.log("bundled", out);
