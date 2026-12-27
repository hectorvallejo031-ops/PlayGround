#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
OUTPUT_DIR="$PROJECT_DIR/dist"
PORT="${PORT:-3000}"
DEPLOYMENT_FILE="/home/runner/work/_temp/omgithub-web/deployment-output.json"

run() {
  /usr/bin/time -p "$@"
}

[[ "$PORT" =~ ^[0-9]+$ ]] || { echo "PORT debe ser un número." >&2; exit 1; }
run mkdir -p "$OUTPUT_DIR" "$(dirname "$DEPLOYMENT_FILE")"
# This project is dependency-free static HTML; copying the entrypoint is its build.
run cp "$PROJECT_DIR/index.html" "$OUTPUT_DIR/index.html"
run python3 -c 'import json,sys; json.dump({"project":sys.argv[1],"directory":sys.argv[2]}, open(sys.argv[3],"w"))' "$PROJECT_DIR" "$OUTPUT_DIR" "$DEPLOYMENT_FILE"
run test -s "$OUTPUT_DIR/index.html"
echo "Serving built static app from $OUTPUT_DIR on port $PORT"
exec /usr/bin/time -p python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$OUTPUT_DIR"
