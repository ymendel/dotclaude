# RTK Command Reference

> Not loaded in context by default. See `rules/RTK.md` for behavioral guidance.

## RTK Commands by Workflow

### Build & Compile (80-90% savings)
```bash
rtk cargo build         # Cargo build output
rtk cargo check         # Cargo check output
rtk cargo clippy        # Clippy warnings grouped by file (80%)
rtk tsc                 # TypeScript errors grouped by file/code (83%)
rtk lint                # ESLint/Biome violations grouped (84%)
rtk prettier --check    # Files needing format only (70%)
rtk next build          # Next.js build with route metrics (87%)
```

### Test (90-99% savings)
```bash
rtk cargo test          # Cargo test failures only (90%)
rtk vitest run          # Vitest failures only (99.5%)
rtk playwright test     # Playwright failures only (94%)
rtk test <cmd>          # Generic test wrapper - failures only
```

### Git (59-80% savings)
```bash
rtk git status          # Compact status
rtk git log             # Compact log (works with all git flags)
rtk git diff            # Compact diff (80%)
rtk git show            # Compact show (80%)
rtk git add             # Ultra-compact confirmations (59%)
rtk git commit          # Ultra-compact confirmations (59%)
rtk git push            # Ultra-compact confirmations
rtk git pull            # Ultra-compact confirmations
rtk git branch          # Compact branch list
rtk git fetch           # Compact fetch
rtk git stash           # Compact stash
rtk git worktree        # Compact worktree
```

Note: Git passthrough works for ALL subcommands, even those not explicitly listed.

### GitHub (26-87% savings)
```bash
rtk gh pr view <num>    # Compact PR view (87%)
rtk gh pr checks        # Compact PR checks (79%)
rtk gh run list         # Compact workflow runs (82%)
rtk gh issue list       # Compact issue list (80%)
rtk gh api              # Compact API responses (26%)
```

### JavaScript/TypeScript Tooling (70-90% savings)
```bash
rtk pnpm list           # Compact dependency tree (70%)
rtk pnpm outdated       # Compact outdated packages (80%)
rtk pnpm install        # Compact install output (90%)
rtk npm run <script>    # Compact npm script output
rtk npx <cmd>           # Compact npx command output
rtk prisma              # Prisma without ASCII art (88%)
```

### Files & Search (60-75% savings)
```bash
rtk ls <path>           # Tree format, compact (65%)
rtk read <file>         # Code reading with filtering (60%)
rtk grep <pattern>      # Search grouped by file (75%)
rtk find <pattern>      # Find grouped by directory (70%)
```

> **Note**: These savings only apply when run as Bash commands. The built-in Read, Grep,
> and Glob tools bypass RTK entirely — use `rtk read`, `rtk grep`, `rtk find` (or their
> unfiltered shell equivalents) via the Bash tool to get compact output.

### Analysis & Debug (70-90% savings)
```bash
rtk err <cmd>           # Filter errors only from any command
rtk log <file>          # Deduplicated logs with counts
rtk json <file>         # JSON structure without values
rtk deps                # Dependency overview
rtk env                 # Environment variables compact
rtk summary <cmd>       # Smart summary of command output
rtk diff                # Ultra-compact diffs
```

### Infrastructure (85% savings)
```bash
rtk docker ps           # Compact container list
rtk docker images       # Compact image list
rtk docker logs <c>     # Deduplicated logs
rtk kubectl get         # Compact resource list
rtk kubectl logs        # Deduplicated pod logs
```

### Network (65-70% savings)
```bash
rtk curl <url>          # Compact HTTP responses (70%)
rtk wget <url>          # Compact download output (65%)
```

### Meta Commands
```bash
rtk gain                # View token savings statistics
rtk gain --history      # View command history with savings
rtk discover            # Analyze Claude Code sessions for missed RTK usage
rtk proxy <cmd>         # Run command without filtering (for debugging)
rtk init                # Add RTK instructions to CLAUDE.md
rtk init --global       # Add RTK to ~/.claude/CLAUDE.md
```

**Don't run `rtk init` in this config, even when rtk prints "Hook outdated — run `rtk init -g`".**
`--global` also writes an `RTK.md` and an `@RTK.md` import into the root `CLAUDE.md`, where this
config keeps `RTK.md` under `rules/` with no import. The hook is registered by hand in
`settings.json` as `rtk hook claude`. When the warning appears, check that entry against what
`rtk init --global --show` reports and change only the command.

**Reading `rtk discover` output:** the "missed savings" totals are an upper bound — the tool reads
pre-hook transcript commands, so commands the hook *did* rewrite still show up as if they ran
un-RTK'd. The adoption-rate number is accurate (post-hook execution). The missed-savings total is
not a measurement. Known upstream and extensively reported.

## Installation and Troubleshooting

```bash
rtk --version         # Should show: rtk X.Y.Z
rtk gain              # Should work (not "command not found")
which rtk             # Verify correct binary
```

⚠️ **Name collision**: If `rtk gain` fails, you may have reachingforthejack/rtk (Rust Type Kit)
installed instead.

## Token Savings Overview

| Category | Commands | Typical Savings |
|----------|----------|-----------------|
| Tests | vitest, playwright, cargo test | 90-99% |
| Build | next, tsc, lint, prettier | 70-87% |
| Git | status, log, diff, add, commit | 59-80% |
| GitHub | gh pr, gh run, gh issue | 26-87% |
| Package Managers | pnpm, npm, npx | 70-90% |
| Files | ls, read, grep, find | 60-75% |
| Infrastructure | docker, kubectl | 85% |
| Network | curl, wget | 65-70% |

Overall average: **60-90% token reduction** on common development operations.

## Actions job logs

Reach for `gh run view` rather than the raw API path. Actions logs carry ANSI escape sequences from
whatever ran inside them, and RTK declines to emit output containing them without
`--allow-escape-sequences` — so `rtk gh api repos/{owner}/{repo}/actions/jobs/{id}/logs` stops with a
refusal on stderr at exit 1, and `rtk proxy` is no escape. Reach for `--log-failed` first, which
returns only the failed steps and is usually the whole question, and `--log` for the entire thing.
`--job <id>` works on its own, so neither form needs a run id:

```bash
rtk gh run view --log-failed --job <job-id>
rtk gh run view --log --job <job-id>
```

Two caveats `gh`'s own help volunteers, both platform-dependent rather than deterministic. Logs come
as a zip by default, with a slower per-job API fallback when `gh` cannot associate jobs with their
logs, and that fallback fails outright once more than 25 job logs are missing. Some lines cannot be
tied to a step and appear under `UNKNOWN STEP`.
