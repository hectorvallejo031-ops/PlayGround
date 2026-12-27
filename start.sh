#!/usr/bin/env bash
set -euo pipefail

run() { /usr/bin/time -p "$@"; }
PROJECT_DIR="$(run pwd -P)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
OPENCODE_WEB_DIR="${OPENCODE_WEB_DIR:?OPENCODE_WEB_DIR must point to the worker metadata directory}"
STATIC_DIR="$PROJECT_DIR/dist"

if [[ -f "$PROJECT_DIR/package.json" ]]; then
  if [[ -f "$PROJECT_DIR/package-lock.json" ]]; then
    run npm ci --no-audit --no-fund
  else
    run npm install --no-audit --no-fund
  fi
  if run node -e "process.exit(require('./package.json').scripts?.build ? 0 : 1)"; then
    run npm run build
  fi
fi

[[ -f "$STATIC_DIR/index.html" ]] || { echo "Built static output is missing $STATIC_DIR/index.html" >&2; exit 1; }
run mkdir -p "$OPENCODE_WEB_DIR"
export PROJECT_DIR STATIC_DIR PORT OPENCODE_WEB_DIR

# Record the exact project and static deployment directory in worker metadata.
run node --input-type=module -e 'import {writeFileSync} from "node:fs"; writeFileSync(`${process.env.OPENCODE_WEB_DIR}/deployment-output.json`, JSON.stringify({project:process.env.PROJECT_DIR,directory:process.env.STATIC_DIR}))'

# Serve the built directory directly; keep this process in the foreground for tmux lifecycle management.
run node --input-type=module - "$PORT" "$STATIC_DIR" <<'NODE'
import { createServer } from 'node:http';
import { readFileSync, statSync } from 'node:fs';
import { extname, resolve, join } from 'node:path';
const port = Number(process.argv[2]);
const root = resolve(process.argv[3]);
const mime = {'.html':'text/html; charset=utf-8','.js':'text/javascript; charset=utf-8','.css':'text/css; charset=utf-8','.json':'application/json','.svg':'image/svg+xml','.png':'image/png','.jpg':'image/jpeg','.webp':'image/webp'};
const server = createServer((req,res) => {
  try {
    const url = new URL(req.url, 'http://localhost');
    let pathname = decodeURIComponent(url.pathname);
    if (pathname === '/') pathname = '/index.html';
    const file = resolve(root, `.${pathname}`);
    if (file !== root && !file.startsWith(root + '/')) { res.writeHead(403); res.end('Forbidden'); return; }
    const actual = statSync(file).isDirectory() ? join(file, 'index.html') : file;
    const body = readFileSync(actual);
    res.writeHead(200, {'Content-Type': mime[extname(actual)] || 'application/octet-stream','Cache-Control':'no-cache','Content-Length':body.length});
    res.end(body);
  } catch { res.writeHead(404, {'Content-Type':'text/plain; charset=utf-8'}); res.end('Not found'); }
});
server.listen(port, '0.0.0.0', () => console.log(`Serving ${root} on 0.0.0.0:${port}`));
NODE
