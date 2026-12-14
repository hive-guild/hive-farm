// Shared Playwright + Chromium DevTools helper for HIVE Farm's CurseForge scripts.
// Environment overrides:
//   HIVE_PLAYWRIGHT_PATH     path or module specifier to Playwright (@playwright/test or playwright)
//   HIVE_CF_PROJECT_ID       CurseForge project ID (defaults to X-Curse-Project-ID in HIVEFarm/HIVEFarm.toc)
//   HIVE_CF_PORT             local DevTools port on 127.0.0.1 (default: 9333)
//   HIVE_CF_BROWSER_PROFILE  Chromium user-data-dir (default: ~/.config/hive/curseforge-browser)
import { spawn } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

export const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

export const sleep = (ms) => new Promise((done) => setTimeout(done, ms));

export function readProjectId(root = ROOT) {
  const override = process.env.HIVE_CF_PROJECT_ID?.trim();
  if (override) {
    if (!/^\d+$/.test(override)) {
      throw new Error(`Ungültige HIVE_CF_PROJECT_ID: "${override}" (nur Ziffern erwartet).`);
    }
    return Number(override);
  }
  const tocPath = join(root, "HIVEFarm", "HIVEFarm.toc");
  const toc = readFileSync(tocPath, "utf8");
  const match = toc.match(/^##\s*X-Curse-Project-ID:\s*(\d+)\s*$/m);
  if (!match) {
    throw new Error(`Keine "## X-Curse-Project-ID" in ${tocPath} gefunden (oder HIVE_CF_PROJECT_ID setzen).`);
  }
  return Number(match[1]);
}

function toImportSpecifier(target) {
  if (target.startsWith("file://")) return target;
  const expanded = target === "~" ? homedir() : target.startsWith("~/") ? join(homedir(), target.slice(2)) : target;
  const abs = resolve(expanded);
  if (existsSync(abs) || expanded.startsWith(".") || expanded.startsWith("/")) {
    return pathToFileURL(abs).href;
  }
  return expanded;
}

export async function loadChromium() {
  const candidates = [];
  const envPath = process.env.HIVE_PLAYWRIGHT_PATH?.trim();
  if (envPath) candidates.push({ label: `HIVE_PLAYWRIGHT_PATH (${envPath})`, spec: toImportSpecifier(envPath) });
  candidates.push(
    { label: "@playwright/test", spec: "@playwright/test" },
    { label: "playwright", spec: "playwright" },
    {
      label: "../../../Website/node_modules/@playwright/test/index.mjs",
      spec: new URL("../../../Website/node_modules/@playwright/test/index.mjs", import.meta.url).href,
    },
  );

  const tried = [];
  for (const { label, spec } of candidates) {
    try {
      const mod = await import(spec);
      const chromium = mod.chromium ?? mod.default?.chromium;
      if (chromium) return chromium;
      tried.push(`${label}: kein chromium-Export`);
    } catch (err) {
      tried.push(`${label}: ${err?.code || err?.message || err}`);
    }
  }
  throw new Error(
    `Playwright konnte nicht geladen werden. Installiere @playwright/test bzw. playwright oder setze HIVE_PLAYWRIGHT_PATH.\n`
      + `Geprüfte Quellen:\n  - ${tried.join("\n  - ")}`,
  );
}

function resolvePort() {
  const raw = (process.env.HIVE_CF_PORT || "9333").trim();
  const port = Number(raw);
  if (!/^\d+$/.test(raw) || port < 1 || port > 65535) {
    throw new Error(`Ungültiger HIVE_CF_PORT: "${raw}" (erwartet 1–65535).`);
  }
  return port;
}

function resolveProfile() {
  const raw = process.env.HIVE_CF_BROWSER_PROFILE?.trim();
  if (!raw) return join(homedir(), ".config", "hive", "curseforge-browser");
  if (raw === "~") return homedir();
  if (raw.startsWith("~/")) return join(homedir(), raw.slice(2));
  return raw;
}

export async function connectBrowser(startUrl) {
  const chromium = await loadChromium();
  const port = resolvePort();
  const profile = resolveProfile();
  const endpoint = `http://127.0.0.1:${port}`;
  const up = () => fetch(`${endpoint}/json/version`).then((r) => r.ok, () => false);

  if (!(await up())) {
    const args = [
      `--user-data-dir=${profile}`,
      `--remote-debugging-port=${port}`,
      "--remote-debugging-address=127.0.0.1",
      "--no-first-run",
      "--no-default-browser-check",
    ];
    if (startUrl) args.push(startUrl);
    spawn("chromium", args, {
      detached: true,
      stdio: "ignore",
      env: { ...process.env, TMPDIR: process.env.TMPDIR || "/tmp" },
    }).unref();
    for (let i = 0; i < 30 && !(await up()); i++) await sleep(1000);
    if (!(await up())) {
      throw new Error(`Chromium DevTools auf ${endpoint} nach 30s nicht erreichbar (Profil: ${profile}).`);
    }
  }
  return chromium.connectOverCDP(endpoint);
}
