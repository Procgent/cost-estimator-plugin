#!/bin/sh
# Cost Estimator collector launcher for the Claude Code plugin.
#
#   ce-launch.sh hook     Stop and SessionStart: runs `cost-estimator-scan turns hook` with the hook's JSON on stdin.
#                         If the pinned scanner is not here yet, starts `fetch` in the background and exits 0.
#   ce-launch.sh notice   SessionStart, not async: `cost-estimator-scan turns notice --tool claude` prints at most a cap line
#                         and a model hint (ST-08.2), from a cache; prints nothing when the scanner is not here yet.
#   ce-launch.sh fetch    Downloads the scanner scanner.lock pins from the company's dashboard, checks its SHA-256
#                         against scanner.lock (not against the server), and moves it into place.
#   ce-launch.sh status   What /cost-estimator:status prints: configured or not, the scanner, the collector's status.
#
# The setup value (and a separate key, for older setups) comes from the plugin's options (CLAUDE_PLUGIN_OPTION_COLLECTOR_CODE
# / _KEY): typed by the developer and kept in the OS keychain, or set by the company in managed settings `pluginConfigs`,
# which only the plugin's hooks receive. Else from the environment (COST_ESTIMATOR_COLLECTOR_CODE / _KEY). They reach the
# scanner in its environment only, never on a command line; the download token goes to curl on standard input.
# Plain POSIX sh: Claude Code runs hooks in bash (Git Bash on Windows). A hook never fails a session: every path exits 0.
set -u

ROOT="${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
# Hooks get CLAUDE_PLUGIN_DATA; a command does not, so /cost-estimator:status passes it as `status <folder>` (an
# assignment in front of `sh` would no longer match the command's allowed tools). Without either, Claude Code's own
# folder for this plugin: <plugin>-<marketplace>.
[ "${1:-}" = status ] && [ -n "${2:-}" ] && CLAUDE_PLUGIN_DATA="$2"
DATA="${CLAUDE_PLUGIN_DATA:-$HOME/.claude/plugins/data/cost-estimator-cost-estimator}"
LOG="$DATA/launcher.log"
LOCK_FILE="$ROOT/scanner.lock"
mkdir -p "$DATA" 2>/dev/null

log() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >> "$LOG" 2>/dev/null; }

code="${CLAUDE_PLUGIN_OPTION_COLLECTOR_CODE:-${COST_ESTIMATOR_COLLECTOR_CODE:-}}"
# Where the setup value came from, for status only: the plugin's option (typed, or managed `pluginConfigs`) or `env`.
from="plugin option"
[ -z "${CLAUDE_PLUGIN_OPTION_COLLECTOR_CODE:-}" ] && from="environment"
key="${CLAUDE_PLUGIN_OPTION_COLLECTOR_KEY:-${COST_ESTIMATOR_COLLECTOR_KEY:-}}"

platform() {
  case "$(uname -s 2>/dev/null)" in
    MINGW* | MSYS* | CYGWIN* | Windows_NT) echo windows-x64 ;;
    Darwin) case "$(uname -m)" in arm64 | aarch64) echo macos-arm64 ;; *) echo macos-x64 ;; esac ;;
    *) case "$(uname -m)" in arm64 | aarch64) echo linux-arm64 ;; *) echo linux-x64 ;; esac ;;
  esac
}

# scanner.lock: "version <x.y.z>", then "<platform id> <file name> <sha256>" per build.
version="$(sed -n 's/^version[[:space:]]\{1,\}\([0-9A-Za-z.-]\{1,\}\)[[:space:]]*$/\1/p' "$LOCK_FILE" 2>/dev/null | head -n 1)"
plat="$(platform)"
line="$(grep -E "^$plat[[:space:]]" "$LOCK_FILE" 2>/dev/null | head -n 1)"
name="$(printf '%s' "$line" | awk '{print $2}')"
want="$(printf '%s' "$line" | awk '{print $3}' | tr 'A-F' 'a-f')"
exe="cost-estimator-scan"
[ "$plat" = windows-x64 ] && exe="cost-estimator-scan.exe"
bin="$DATA/bin/$version/$exe"

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum < "$1" | cut -d' ' -f1
  else shasum -a 256 < "$1" | cut -d' ' -f1; fi
}

# One field of the code's JSON ("ce1." + base64url): server, org or token. No value is ever logged.
field() {
  b64="$(printf '%s' "${code#ce1.}" | tr '_-' '/+')"
  case $((${#b64} % 4)) in 2) b64="$b64==" ;; 3) b64="$b64=" ;; esac
  json="$(printf '%s' "$b64" | base64 -d 2>/dev/null || printf '%s' "$b64" | base64 -D 2>/dev/null)"
  printf '%s' "$json" | sed -n "s/.*\"$1\":\"\\([^\"]*\\)\".*/\\1/p"
}

run_scanner() {
  COST_ESTIMATOR_COLLECTOR_CODE="$code"
  export COST_ESTIMATOR_COLLECTOR_CODE
  if [ -n "$key" ]; then COST_ESTIMATOR_COLLECTOR_KEY="$key"; export COST_ESTIMATOR_COLLECTOR_KEY; fi
  COST_ESTIMATOR_LAUNCHER=plugin
  export COST_ESTIMATOR_LAUNCHER
  exec "$bin" "$@"
}

hook() {
  if [ -z "$code" ]; then
    rm -f "$DATA/configured" 2>/dev/null
    log "not configured: no setup value in the plugin's options, managed settings or COST_ESTIMATOR_COLLECTOR_CODE"
    exit 0
  fi
  # For status, which runs as a command and cannot see the value: where it came from, never the value itself.
  printf '%s\n' "$from" > "$DATA/configured" 2>/dev/null
  if [ -z "$version" ] || [ -z "$name" ]; then
    log "scanner.lock pins no scanner for $plat"
    exit 0
  fi
  date -u +%Y-%m-%dT%H:%M:%SZ > "$DATA/last-hook" 2>/dev/null
  if [ -f "$bin" ]; then run_scanner turns hook; fi
  # First run or a new version: download in the background; the next hook collects what this one missed.
  nohup sh "$0" fetch < /dev/null > /dev/null 2>&1 &
  exit 0
}

notice() {
  [ -n "$code" ] && [ -f "$bin" ] || exit 0
  run_scanner turns notice --tool claude
}

fetch() {
  [ -n "$code" ] && [ -n "$version" ] && [ -n "$name" ] && [ -n "$want" ] || exit 0
  [ -f "$bin" ] && exit 0
  # At most one download at a time, and at most one failed attempt an hour.
  if ! mkdir "$DATA/fetch.lock" 2>/dev/null; then
    if [ -n "$(find "$DATA/fetch.lock" -maxdepth 0 -mmin +60 2>/dev/null)" ]; then rmdir "$DATA/fetch.lock" 2>/dev/null; fi
    mkdir "$DATA/fetch.lock" 2>/dev/null || exit 0
  fi
  trap 'rmdir "$DATA/fetch.lock" 2>/dev/null' EXIT
  if [ -f "$DATA/fetch.failed" ] && [ -z "$(find "$DATA/fetch.failed" -mmin +60 2>/dev/null)" ]; then exit 0; fi

  server="$(field server)"
  org="$(field org)"
  token="$(field token)"
  if [ -z "$server" ] || [ -z "$org" ] || [ -z "$token" ]; then
    log "the collector code is damaged: copy it again from the dashboard"
    touch "$DATA/fetch.failed"
    exit 0
  fi

  mkdir -p "$DATA/bin/$version"
  part="$DATA/bin/$version/$exe.part"
  url="${server%/}/v1/orgs/$org/downloads/$version/$name"
  log "downloading scanner $version for $plat"
  # The token goes to curl on standard input, so it is in no process list. -C - resumes a cut download.
  if ! printf 'Authorization: Bearer %s\n' "$token" | curl -fsSL --retry 2 --connect-timeout 20 -C - -H @- -o "$part" "$url" 2>> "$LOG"; then
    log "download failed ($url); trying again in an hour"
    touch "$DATA/fetch.failed"
    exit 0
  fi
  got="$(sha256 "$part")"
  if [ "$got" != "$want" ]; then
    rm -f "$part"
    log "refused: the download does not match scanner.lock ($got, expected $want); deleted, nothing runs"
    touch "$DATA/fetch.failed"
    exit 0
  fi
  chmod +x "$part" 2>/dev/null
  mv -f "$part" "$bin"
  rm -f "$DATA/fetch.failed"
  # Keep this version and the one before it.
  previous="$(cat "$DATA/current" 2>/dev/null)"
  printf '%s\n' "$version" > "$DATA/current"
  for d in "$DATA"/bin/*; do
    v="$(basename "$d")"
    [ "$v" = "$version" ] || [ "$v" = "$previous" ] || rm -rf "$d"
  done
  log "scanner $version ready"
}

status() {
  echo "Cost Estimator collector (Claude Code plugin)"
  # A command gets no plugin options (only hooks do), so without the value here, say what the last hook saw.
  if [ -n "$code" ]; then echo "  Configured    yes ($from)"
  elif [ -s "$DATA/configured" ]; then echo "  Configured    yes ($(head -n 1 "$DATA/configured"), as the last hook saw it)"
  else echo "  Configured    no: ask your admin, or set the setup value in /plugin, cost-estimator, options"; fi
  echo "  Pinned        ${version:-none} ($plat)"
  if [ -f "$bin" ]; then echo "  Scanner       downloaded"; else echo "  Scanner       not downloaded yet (it downloads after the next answer)"; fi
  [ -f "$DATA/last-hook" ] && echo "  Last hook     $(cat "$DATA/last-hook")"
  [ -f "$LOG" ] && echo "  Launcher log  $(tail -n 1 "$LOG")"
  if [ -f "$bin" ] && [ -n "$code" ]; then run_scanner status; fi
}

case "${1:-hook}" in
  hook) hook ;;
  notice) notice ;;
  fetch) fetch ;;
  status) status ;;
  *) echo "usage: ce-launch.sh hook | notice | fetch | status" >&2 ;;
esac
exit 0
