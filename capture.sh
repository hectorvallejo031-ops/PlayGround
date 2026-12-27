#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR for screenshot evidence}"
RUNTIME_DIR="${RUNTIME_DIR:-/home/runner/work/_temp/omgithub-runtime}"
PLAYWRIGHT_DIR="${HOME}/.local/share/omgithub-playwright"

run() {
  /usr/bin/time -p "$@"
}

run mkdir -p "$CAPTURE_DIR"
run node --input-type=module - "$CAPTURE_URL" "$CAPTURE_DIR" "$PLAYWRIGHT_DIR" <<'NODE'
import { createRequire } from 'node:module'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'

const [url, output, playwrightDir] = process.argv.slice(2)
const require = createRequire(join(playwrightDir, 'package.json'))
const { chromium } = require('playwright')
const config = JSON.parse(readFileSync(join(playwrightDir, process.platform === 'darwin' ? 'metal.json' : 'linux.json'), 'utf8'))
if (process.platform === 'linux') {
  try { process.env.DISPLAY ||= ':' + readFileSync(join(playwrightDir, 'display'), 'utf8').trim() } catch {}
}
const transient = error => Object.assign(error, { exitCode: 75 })
let browser
let exitCode = 0
try {
  const launch = { ...config.browser.launchOptions, timeout: 30000 }
  // Use the worker's installed Chromium when the configured Playwright revision is absent.
  if (process.platform === 'linux' && !launch.executablePath) launch.executablePath = '/usr/bin/chromium'
  browser = await chromium.launch(launch).catch(transient)
  for (const [name, width, height] of [['desktop', 1440, 900], ['mobile', 390, 844]]) {
    const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 }).catch(transient)
    page.setDefaultTimeout(30000)
    let pageError = null
    page.on('pageerror', error => { pageError ||= error })
    let response
    try {
      response = await page.goto(url, { waitUntil: 'load', timeout: 45000 })
    } catch (error) {
      await page.close().catch(() => {})
      throw transient(error)
    }
    if (!response?.ok()) {
      const status = response?.status()
      await page.close().catch(() => {})
      throw Object.assign(new Error(`Preview devolvió HTTP ${status ?? 'sin respuesta'}`), {
        exitCode: !status || [408, 429, 500, 502, 503, 504].includes(status) ? 75 : 1
      })
    }
    try {
      await page.waitForFunction(() => {
        const canvas = document.querySelector('#game canvas')
        const title = document.querySelector('.title')
        return document.visibilityState !== 'hidden' && canvas && canvas.width > 0 && canvas.height > 0 && title?.textContent?.includes('CIUDAD DEL SOL')
      }, { timeout: 35000 })
      await page.locator('#game canvas').waitFor({ state: 'visible', timeout: 10000 })
      await page.waitForTimeout(1200)
      if (pageError) throw new Error(`Error de ejecución de la app: ${pageError.message}`)
      await page.screenshot({ path: join(output, `final-${name}.png`), fullPage: false, timeout: 30000 })
      console.log(`Captura ${name} lista: ${width}x${height}`)
    } catch (error) {
      if (error.exitCode) throw error
      if (error.name === 'TimeoutError' || !browser.isConnected()) {
        throw transient(new Error(`No se pudo completar la carga/captura ${name}: ${error.message}`))
      }
      throw error
    } finally {
      await page.close().catch(() => {})
    }
  }
} catch (error) {
  console.error(error)
  exitCode = error.exitCode || 1
} finally {
  await browser?.close().catch(error => { console.error(error); exitCode ||= 75 })
}
process.exitCode = exitCode
NODE
