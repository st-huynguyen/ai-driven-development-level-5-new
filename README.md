# AI-Driven Development Level 5 · Enforcement

Sample Next.js project that implements AI-Driven Development Level 5: rules are enforced by tools (agent hooks, git hooks, CI, merge policy) instead of instructions the agent may forget.

[`wiki.html`](wiki.html) is the source of truth for the setup: what each layer must do and why. This README doesn't restate it; it only says where each section lives in the repo.

| Wiki section     | Files                                                                                                             |
| ---------------- | ----------------------------------------------------------------------------------------------------------------- |
| 1 · Agent hooks  | `.claude/settings.json`, `.claude/hooks/` (tests: `test-guards.sh`)                                               |
| 2 · Git hooks    | `lefthook.yml`, `"prepare"` script in `package.json`                                                              |
| 3 · CI gate      | `.github/workflows/ci.yml`, `.github/actions/setup/action.yml`                                                    |
| 4 · Merge policy | `.github/rulesets/main-protection.json` (applied by the owner, see below)                                         |
| 5 · Anti-bypass  | `eslint.config.mjs`, `--disable-nosem` / `--ignore-gitleaks-allow` in CI and `lefthook.yml`, `.github/CODEOWNERS` |

## Getting started

Requirements:

- Node.js, version in [`.nvmrc`](.nvmrc)
- pnpm, version in `packageManager` of [`package.json`](package.json) (`corepack enable` picks it up). Don't use npm, yarn or bun.
- gitleaks, used by the `pre-commit` hook: `brew install gitleaks`
- jq, used by the agent hooks in `.claude/hooks/` (they block every tool call without it): `brew install jq`

```bash
pnpm install   # also installs the git hooks (lefthook, via the "prepare" script)
pnpm dev       # http://localhost:3000
```

## Commands

```bash
pnpm dev           # dev server (Turbopack)
pnpm build         # production build
pnpm start         # serve the production build
pnpm lint          # ESLint
pnpm format        # Prettier, write fixes
pnpm format:check  # Prettier, check only
pnpm typecheck     # next typegen && tsc --noEmit
pnpm test          # Vitest
bash .claude/hooks/test-guards.sh   # tests for the agent hooks
```

## How changes reach `main`

Through a pull request only: the 7 CI checks (`lint`, `typecheck`, `test`, `build`, `gitleaks`, `semgrep`, `dependency-review`) must be green, and one person other than the last pusher must approve. Changes to the files listed in [`.github/CODEOWNERS`](.github/CODEOWNERS) also need a code owner's approval. Don't skip the git hooks: fix what they report.

## Applying the ruleset (owner only)

GitHub doesn't read `.github/rulesets/main-protection.json` by itself: the owner applies it, and never changes the ruleset in the UI without updating the file.

- First time: Settings → Rules → Rulesets → New ruleset → **Import a ruleset**, or `gh api -X POST repos/<owner>/<repo>/rulesets --input .github/rulesets/main-protection.json`
- Update: `gh api -X PUT repos/<owner>/<repo>/rulesets/<id> --input .github/rulesets/main-protection.json` (get `<id>` from `gh api repos/<owner>/<repo>/rulesets`)
- When a PR renames or removes a required check, apply the new ruleset **before** merging that PR, or it waits forever for a check that no longer exists.
