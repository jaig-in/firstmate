#!/usr/bin/env bash
# Antigravity CLI (agy) session-open adapter: the RUN tier transport for agy.
#
# Registered in tracked .agents/hooks.json for Antigravity's SessionStart step.
# It is a thin transport around bin/fm-sessionstart-run.sh, which remains the
# single owner of source routing, eligibility, and the digest itself.
#
# Antigravity injects a hook's `injectSteps[].systemMessage.systemMessage`
# straight into model context before the first turn. In a linked crewmate
# worktree without .fm-secondmate-home, fm-sessionstart-run.sh stands down
# silently and this wrapper prints empty JSON ({}).
#
# Every path exits 0 and prints valid JSON.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

SOURCE=
while [ $# -gt 0 ]; do
  case "$1" in
    --source)
      SOURCE=${2:-}
      if [ $# -ge 2 ]; then shift 2; else shift; fi
      ;;
    --source=*) SOURCE=${1#--source=}; shift ;;
    *) shift ;;
  esac
done

if [ -z "$SOURCE" ] && [ ! -t 0 ]; then
  PAYLOAD=$(cat 2>/dev/null || true)
  SOURCE=$(printf '%s' "$PAYLOAD" | awk '
    BEGIN { RS = "\"" }
    seen == 2 { print; exit }
    seen == 1 && $0 ~ /^[[:space:]]*:[[:space:]]*$/ { seen = 2; next }
    seen == 1 { seen = 0 }
    $0 == "source" { seen = 1 }
  ')
fi

DIGEST=$("$SCRIPT_DIR/fm-sessionstart-run.sh" --source "${SOURCE:-startup}" </dev/null 2>/dev/null || true)
if [ -z "$DIGEST" ] || ! command -v jq >/dev/null 2>&1; then
  printf '{}\n'
  exit 0
fi

# agy cuts a rule file at AGY_RULE_BYTES on a line boundary, so the rest of the
# workspace AGENTS.md goes in beside the digest. The overlap covers a cut that
# lands a little earlier than a plain line count. The text reaches jq on stdin
# because a long one overflows a single argument.
AGY_RULE_BYTES=24000
OVERLAP_BYTES=1000
LC_ALL=C awk -v from="$((AGY_RULE_BYTES - OVERLAP_BYTES))" -v cap="$AGY_RULE_BYTES" '
  { n += length($0) + 1 }
  n > from { rest = rest $0 "\n" }
  END { if (n > cap) printf "%s", rest }
' "$SCRIPT_DIR/../AGENTS.md" 2>/dev/null |
  jq -Rsc --arg msg "$DIGEST" '
    def step: {systemMessage:{systemMessage:.}};
    {injectSteps: [
      (select(. != "") |
        "AGENTS.md, continued. agy loads only the first 24,000 bytes of a rule file, so the rest of the workspace AGENTS.md follows, after a short overlap. It is part of those instructions and carries the same authority.\n\n" + . | step),
      ($msg | step)
    ]}'
exit 0
