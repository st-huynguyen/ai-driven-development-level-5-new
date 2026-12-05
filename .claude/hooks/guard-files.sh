#!/usr/bin/env bash
# PreToolUse guard for the Read and Grep tools (layer 1, section 1.2.1 of docs/level-5-enforcement.md).
# Blocks reading .env files (any case, or a glob for one), except templates.
# Exit 0 = allow, exit 2 = block (stderr is shown to the agent).
set -uo pipefail

. "$(dirname "$0")/env-names.sh"

input="$(cat)"
paths="$(jq -r '.tool_input | (.file_path, .path, .glob) // empty' <<<"$input")"

while IFS= read -r p; do
  [ -z "$p" ] && continue
  if is_secret_env_name "$(basename -- "$p")"; then
    echo "Blocked by .claude/hooks/guard-files.sh: '$p' holds secrets and cannot be read by the agent. Use .env.example to see which variables exist." >&2
    exit 2
  fi
done <<<"$paths"

exit 0
