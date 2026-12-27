#!/usr/bin/env bash
set -euo pipefail
run() { /usr/bin/time -p "$@"; }
SCRIPT_PATH="$(run realpath "$0")"
PROJECT_DIR="$(run dirname "$SCRIPT_PATH")"
cd "$PROJECT_DIR"
: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL to capture}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR to the evidence output directory}"
export CAPTURE_URL CAPTURE_DIR
run mkdir -p "$CAPTURE_DIR"

run node --input-type=module - "$CAPTURE_URL" "$CAPTURE_DIR" <<'NODE'
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
const runtime = join(process.env.HOME, '.local/share/omgithub-playwright');
const require = createRequire(join(runtime, 'package.json'));
const { chromium } = require('playwright');
const config = JSON.parse(readFileSync(join(runtime, process.platform === 'darwin' ? 'metal.json' : 'linux.json'), 'utf8'));
if (process.platform === 'linux') process.env.DISPLAY ||= ':' + readFileSync(join(runtime, 'display'), 'utf8').trim();
const url = process.argv[2];
const output = process.argv[3];
const transient = error => Object.assign(error instanceof Error ? error : new Error(String(error)), { exitCode: 75 });
let browser;
let exitCode = 0;
try {
  browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 }).catch(transient);
  for (const [name, width, height] of [['desktop', 1280, 820], ['mobile', 390, 844]]) {
    const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 }).catch(transient);
    page.setDefaultTimeout(30000);
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    let response;
    try { response = await page.goto(url, { waitUntil: 'load', timeout: 45000 }); }
    catch (error) { throw transient(error); }
    if (!response) throw transient(new Error(`No navigation response from ${url}`));
    if (response.status() >= 500 || response.status() === 408 || response.status() === 429)
      throw transient(new Error(`Preview temporarily returned HTTP ${response.status()}`));
    if (!response.ok()) throw new Error(`Preview returned HTTP ${response.status()} for ${url}`);
    await page.locator(process.env.CAPTURE_READY_SELECTOR || 'body').waitFor({ state: 'visible' });
    await page.evaluate(() => document.fonts.ready);
    await page.waitForTimeout(500);
    const rendered = await page.evaluate(() => ({
      text: (document.body?.innerText || '').trim(),
      title: document.title,
      viewport: { width: innerWidth, height: innerHeight },
      canvas: [...document.querySelectorAll('canvas')].some(el => el.width > 0 && el.height > 0),
      racers: document.querySelectorAll('#roster .driver').length,
      heading: Boolean(document.querySelector('h1'))
    }));
    if (!rendered.text || rendered.text.length < 30 || !rendered.heading || !rendered.canvas || rendered.racers !== 10)
      throw new Error(`Rendered content check failed on ${name}: ${JSON.stringify(rendered)}`);
    if (errors.length) throw new Error(`Browser rendering error on ${name}: ${errors.join('; ')}`);
    try { await page.screenshot({ path: join(output, `final-${name}.png`), timeout: 30000 }); }
    catch (error) { if (!browser.isConnected() || error.name === 'TimeoutError') throw transient(error); throw error; }
    await page.close();
    console.log(`Captured ${name} at ${width}x${height}: ${rendered.title}`);
  }
} catch (error) {
  console.error(error?.stack || error);
  exitCode = error?.exitCode || 1;
} finally {
  if (browser) {
    try { await browser.close(); }
    catch (error) { console.error(error); if (!exitCode) exitCode = 75; }
  }
}
process.exitCode = exitCode;
NODE
