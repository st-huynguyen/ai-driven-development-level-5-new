#!/usr/bin/env bash
# PreToolUse guard for the Bash tool (wiki.html section 1.2.1).
# Blocks destructive commands, commands that skip the git hooks, and commands that touch env files (secrets).
# Reads the hook JSON on stdin. Exit 0 = allow, exit 2 = block (stderr is shown to the agent).
set -uo pipefail

# Without jq the input can't be read: block every command instead of letting them all through.
command -v jq >/dev/null 2>&1 || {
  echo "Blocked by .claude/hooks/guard-bash.sh: jq is not installed, so this command can't be checked. Ask the user to install it: brew install jq" >&2
  exit 2
}

input="$(cat)"
cmd="$(jq -r '.tool_input.command // empty' <<<"$input")"
[ -z "$cmd" ] && exit 0

. "$(dirname "$0")/env-names.sh"

block() {
  echo "Blocked by .claude/hooks/guard-bash.sh: $1" >&2
  exit 2
}

# Start of a command: line start, after ; & | ( ` {, or after a keyword or wrapper that runs the
# next word as a command (do rm, then rm, xargs rm, find -exec rm, sudo rm, env rm, ...).
# Then any VAR=value words (FOO=1 git commit); after a wrapper also its options (xargs -0 rm).
V='([A-Za-z_][A-Za-z0-9_]*=[^[:space:];&|]*[[:space:]]+)*'
W='(-[^[:space:];&|]*[[:space:]]+|[A-Za-z_][A-Za-z0-9_]*=[^[:space:];&|]*[[:space:]]+)*'
WRAP='do|then|else|elif|xargs|-exec|-execdir|-ok|exec|command|builtin|env|nohup|time|nice|sudo|doas'
S="((^|[;&|(\`{])[[:space:]]*${V}|(^|[[:space:];&|(\`{])(${WRAP})[[:space:]]+${W})"
# rm, also as /bin/rm or \rm.
RM="${S}"'([^[:space:];&|]*/)?\\?rm'
# git plus global options before the subcommand (git -C dir, git -c key=value, git --no-pager).
GIT="${S}"'([^[:space:];&|]*/)?git([[:space:]]+-[^[:space:];&|]+([[:space:]]+[^-[:space:];&|][^[:space:];&|]*)?)*[[:space:]]+'

# 1. Destructive commands
if grep -qE "${RM}[[:space:]]" <<<"$cmd"; then
  if grep -qE "${RM}[[:space:]]+([^;&|]*[[:space:]])?-[a-zA-Z]*([rR][a-zA-Z]*f|f[a-zA-Z]*[rR])" <<<"$cmd" ||
     { grep -qE "${RM}[[:space:]]+([^;&|]*[[:space:]])?(-[a-zA-Z]*[rR]|--recursive)([[:space:]]|$)" <<<"$cmd" &&
       grep -qE "${RM}[[:space:]]+([^;&|]*[[:space:]])?(-[a-zA-Z]*f|--force)([[:space:]]|$)" <<<"$cmd"; }; then
    block "'rm -rf' is not allowed. Delete specific files without -rf, or ask the user to do it."
  fi
fi

if grep -qE "${GIT}push[[:space:]]+([^;&|]*[[:space:]])?(--force[a-z-]*|-[a-zA-Z]*f([[:space:]]|$)|\+[^[:space:]]+)" <<<"$cmd"; then
  block "force push is not allowed. Push normally and open a pull request."
fi

if grep -qE "${GIT}reset[[:space:]][^;&|]*--hard" <<<"$cmd"; then
  block "'git reset --hard' discards work and is not allowed. Use 'git stash' or ask the user."
fi

# 2. Commands that skip the git hooks (layer 2)
# Quoted text with a space in it is an argument such as a commit message, not a flag: drop it.
# Then drop the remaining quotes, since "--no-verify" is the same flag to the shell.
unquoted="$(sed -E "s/'[^']*[[:space:]][^']*'//g; s/\"[^\"]*[[:space:]][^\"]*\"//g; s/[\"'\\\\]//g" <<<"$cmd")"
hook_block() {
  block "$1 skips the git hooks and is not allowed. Fix what the hooks report instead."
}
if grep -qE "${GIT}[^;&|]*--no-verify([[:space:]]|$)" <<<"$unquoted"; then
  hook_block "--no-verify"
fi
# git commit -n is short for --no-verify (git push -n is a dry run and stays allowed).
if grep -qE "${GIT}commit[[:space:]]+([^;&|]*[[:space:]])?-[a-zA-Z]*n[a-zA-Z]*([[:space:]]|$)" <<<"$unquoted"; then
  hook_block "'git commit -n'"
fi
# LEFTHOOK=0 or LEFTHOOK=false turns lefthook off, before a command or exported.
if grep -qE '(^|[^A-Za-z0-9_])LEFTHOOK=(0|false)([^A-Za-z0-9_]|$)' <<<"$unquoted"; then
  hook_block "LEFTHOOK=0"
fi
# core.hooksPath points git at another hooks folder (git config, git -c). Keys are case-insensitive.
if grep -qiE "${S}([^[:space:];&|]*/)?git[[:space:]][^;&|]*core\.hookspath" <<<"$unquoted"; then
  hook_block "Changing core.hooksPath"
fi

# 3. Commands that touch env files (templates are allowed).
# Split into words on shell punctuation, so ./.env, {.env.local,} and --env-file=.env each yield a word.
split_words() { tr -s "[:space:];&|()<>=:{},\`" '\n'; }
env_block() {
  block "commands that touch '$1' are not allowed: it holds secrets. Use .env.example to see which variables exist."
}
# Names: drop quotes and backslashes first (.e"n"v and .\env are .env to the shell).
while IFS= read -r word; do
  case "$word" in "" | *[*?[]*) continue ;; esac
  is_secret_env_name "${word##*/}" && env_block "$word"
done < <(tr -d "\\\\\"'" <<<"$cmd" | split_words)
# Globs (.en?.local, .e*): only outside quotes, where the shell expands them ('s|.*|x|' is a regex).
while IFS= read -r word; do
  case "$word" in *[*?[]*) is_secret_env_name "${word##*/}" && env_block "$word" ;; esac
done < <(sed -E "s/'[^']*'//g; s/\"[^\"]*\"//g" <<<"$cmd" | split_words)

exit 0
