# AI-Driven Development Level 5 · Enforcement

Sample Next.js project that implements AI-Driven Development Level 5: rules are enforced by tools (agent hooks, git hooks, CI, merge policy) instead of instructions the agent may forget.

- [`wiki.html`](wiki.html) is the source of truth for the setup.
- [`docs/level-5-enforcement.md`](docs/level-5-enforcement.md) describes how this repo implements it, with the same section numbers as the wiki.

## Getting started

Requirements:

- Node.js, version in [`.nvmrc`](.nvmrc)
- pnpm, version in `packageManager` of [`package.json`](package.json) (`corepack enable` picks it up). Don't use npm, yarn or bun.
- gitleaks, used by the `pre-commit` hook: `brew install gitleaks`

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
