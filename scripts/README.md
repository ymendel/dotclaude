# scripts/

Tooling for maintaining this repo's setup — keeping skills in sync with a
separate team skills repo (`compare-skills.sh`, `sync-skill.sh` — see
[ADR 0001](../docs/adr/0001-skill-maintenance-via-parallel-repos.md) for the
why), tracking which skills and agents actually get used (`usage-report.sh`)
and how sessions actually ran (`session-meta-report.py`),
watching the always-loaded rule set for growth (`rules-floor.sh`, with
`rules-sections.py` for per-section detail), and
verifying the declared prerequisites are present
(`check-prerequisites.sh`). Also includes the statusline wrapper and its context-reading writer
(`statusline.sh`, `statusline-context-cache.sh`), a reader for settings.json that tells a
real change from an external tool's reformatting (`compare-settings-json.py`), a
review of the allow entries that pile up in every project's `settings.local.json`
(`local-allow.sh`), and runtime workarounds for Claude Code bugs
(`enospc-workaround.sh`).

## `compare-skills.sh`

Report drift between the two repos.

For each skill present in both, prints whether the contents differ and which
side has the more recent commit (so you can decide which direction to
propagate). For skills present on only one side, lists them at the bottom so
you can decide whether to share or pull.

Comparison respects each side's `.gitignore` by enumerating files via
`git ls-files`, so build artifacts (`__pycache__/`, `*.pyc`, etc.) and other
local-only files don't surface as drift.

### Usage

```
./scripts/compare-skills.sh [-v] [skill-name ...]
```

Pass skill names to compare only those. With no arguments, scans every skill
present on both sides. `-v` prints unified diffs for files that differ.

Exit status: `0` if all compared skills are identical, `1` if at least one
differs, `2` for invalid arguments or missing paths.

### Configuration

Defaults assume the team checkout lives at `$HOME/dev/team-skills/`. Override
via environment variables:

```
MINE=$HOME/dev/projects/mine/dotclaude/skills    # default
THEIRS=$HOME/path/to/team-skills/skills          # override as needed
```

Both repos must be working git checkouts — commit-date arrows and gitignore
filtering both rely on `git` running inside each tree.

## `sync-skill.sh`

Copy one skill between the two repos, in either direction.

```
./scripts/sync-skill.sh <skill-name> --to-mine | --to-theirs [--dry-run]
```

Overwrites the destination with the source's contents, including deletions,
so the two skill directories match exactly afterward. The set of files to
copy is the source side's `git ls-files -co --exclude-standard` view of the
skill (same definition `compare-skills.sh` uses). Destination-side
gitignored files (build artifacts, local notes) are left alone.

The destination's working tree must be clean for the skill: if
`git status --porcelain -- skills/<name>` is non-empty on the destination
side, the sync is refused (exit 1). Commit, stash, or discard those changes
first.

Each run prints the file-level change set (`+` added, `~` modified,
`-` removed) and a count. `--dry-run` shows the same output without applying
anything.

### Dependency warning

`sync-skill.sh` runs three heuristic checks before applying, and prints a
warning when any fire:

- **Outward references:** the source skill's files mention `rules/`,
  `hooks/`, or `settings.json`. Catches skills that explicitly call out
  their dependencies.
- **Inward references:** files under the source repo's `rules/`, `hooks/`,
  `agents/`, or `settings.json` mention the skill name. Catches dependencies
  that point *into* the skill from outside.
- **Missing companions:** code/script filenames (`.sh`, `.py`, etc.) named
  in the skill's markdown docs that don't exist anywhere inside the skill
  directory. Catches the "documented but not shipped" shape — e.g. setup.md
  tells the adopter to copy a script that lives elsewhere in the source
  repo and won't travel with the skill.

Each check can produce false positives (a skill that just happens to
mention "rules/" in passing, a markdown code-block example name like
`test.py`) or false negatives (an implicit dependency not named anywhere).
The warnings list likely-affected paths — none of them are copied by the
sync. Bring them across by hand if the destination needs them. See
[ADR 0001](../docs/adr/0001-skill-maintenance-via-parallel-repos.md) for
the reasoning.

### Exit status

- `0` Sync (or dry-run) completed.
- `1` Destination has uncommitted changes for this skill — refused.
- `2` Invalid arguments, missing paths, or skill not found on source side.

## `usage-report.sh`

Report how much of the setup actually gets used.

```
./scripts/usage-report.sh [--no-snapshot]
```

Scans Claude Code session transcripts (`$HOME/.claude/projects`) for `Skill`
and `Agent` tool calls, cross-references them against the `skills/` and
`agents/` inventory, and prints each item's count — with the unused ones
called out per section. Items invoked but absent from the inventory
(built-in agents, removed skills) are listed separately.

A count is a count of loads. A loaded skill stays in context for the rest of
the session, so it is usually counted once however much work it then governs,
and a slash command the user types is not a tool call and is not counted.

### Coverage

For the skills that govern a visible action, the report pairs the two and
prints how many of the sessions that did the action loaded the skill before
its first instance:

| Skill | Action |
| :-- | :-- |
| `commit-message-guide` | a `git commit`, other than `--no-edit` and `--fixup` |
| `adr` | a Write or Edit to `docs/adr/*.md` |
| `session-handoff` | a Write to a top-level `.claude/handoffs/*.md` |

A low ratio means the skill is being bypassed, which an invocation count can't
show. Each run appends one row per pair to `usage-data/coverage-history.tsv`.

### Snapshots and the retention window

Transcripts rotate after roughly 30 days, so any single scan only sees usage
within that window — a one-off run can never show a longer trend. To work
around that, each run appends a dated snapshot (one row per skill/agent) to
`usage-data/usage-history.tsv`, accumulating history the transcripts
themselves discard. `--no-snapshot` prints the report without writing.

The history file lives under `usage-data/`, which the repo's allowlist
`.gitignore` excludes — it's local working data, not committed. The report
header states the actual window covered, so a `0` reads as "not invoked in
the window," not "never."

### Configuration

```
REPO=...           # repo root; default is the script's parent dir
PROJECTS_DIR=...   # transcripts; default $HOME/.claude/projects
HISTORY_FILE=...   # snapshot log; default $REPO/usage-data/usage-history.tsv
COVERAGE_FILE=...  # coverage log; default $REPO/usage-data/coverage-history.tsv
WINDOW_DAYS=...    # lookback in days; default 30
```

Requires bash 4+ (associative arrays, `mapfile`, namerefs) and `jq`.

Snapshots before 2026-11-19 counted every occurrence of the invocation marker,
and a transcript repeats each invocation in the request blob that follows it.
The 2026-11-12 row ran about 2.6 times the real figure (483 skill matches
against 187 Skill calls). When the duplication began is unknown, so don't read
a trend across that date.

### Exit status

- `0` Report produced.
- `2` A configured path is missing or arguments are invalid.

## `session-meta-report.py`

Aggregate the per-session JSON that `/insights` leaves in
`usage-data/session-meta/`, so a synthesis can read the trend rather than the
whole-range totals the HTML report carries.

```
./scripts/session-meta-report.py [session-meta-dir]
```

Buckets sessions by ISO week and by project and prints counts and straight
ratios — tool calls, error rate, error categories, interruptions per session,
project mix, capability adoption, duration skew. It applies no thresholds and
makes no judgments; reading the output is the synthesis author's job.

Companion to `usage-report.sh`, and easy to confuse with it. That one counts
**skill and agent invocations** and appends to a history file that outlives
transcript rotation. This one describes **how sessions ran**, reading a cache
`/insights` maintains incrementally — it adds a file the first time it sees a
transcript and rewrites only the ones that changed. How long an entry stays is
not known. The 2026-11-19 run held nothing from before 2026-10-20, though the
2026-09-09 run had held sessions back to 2026-08-10. The 2026-12-15 run still
held sessions from 2026-10-20, whose transcripts had rotated by then. Treat a
month skipped between runs as lost until the mechanism is known.

### The synthesis procedure

Roughly monthly. `usage-data/README.md` maps the files; this is the method.

1. **Run `/insights`.** It writes `usage-data/session-meta/*.json` and a dated
   HTML report.
2. **Establish coverage before reading any trend.** Run this script and read the
   retention-check section: it prints the earliest sessions with their
   last-touched dates, and the real edge is where start dates become continuous.
   Set `RETENTION_EDGE` in the script to match — the trend sections drop
   everything before it.
3. **Check what the run actually produced.** The field-presence section lists the
   keys present across all session files. The model-analyzed fields — goal
   achievement, satisfaction, friction type — are *not* in `session-meta`; they
   exist only in the report's HTML and only when its LLM pass yields something.
   Confirm with `grep -c 'class="empty"' usage-data/report-<date>.html`. **A count
   above zero means re-run `/insights` before reading anything.** The analysis pass
   fails silently — it reports a normal session count while every model-derived
   section renders "No data", which reads like a finding rather than a failure.
   This happened on 2026-09-09: the first run produced six empty sections and a
   26.5K report, the re-run 36 minutes later produced none and a 68.4K one. Only if
   a re-run reproduces the emptiness is it worth writing a mechanical-signal-only
   synthesis, and then say so at the top rather than quietly changing what the
   document measures.
4. **Read weekly, not monthly.** A window that opens and closes mid-month makes
   calendar buckets compare unequal spans.
5. **Rule out the two cheap explanations before attributing any rate change.**
   Project mix moving — the script prints per-week mix beside per-project error
   rates — and configuration landing in the same period, via
   `git log --since=<date> -- hooks/ settings.json rules/`. A step change points
   at something landing; a drift usually doesn't. Then run
   `./scripts/command-failure-report.py` for what "Command Failed" is made of,
   with its `WINDOW_START` set to the same edge.
6. **Take skill and agent counts from `usage-data/usage-history.tsv`**, not from
   the report. That track was built to survive rotation, and its own section
   above explains why raw counts between runs aren't comparable while the trend
   is.
7. **Audit every suggestion the report makes before recommending any of it.**
   Check each one against the rules for redundancy. The report infers the
   configuration from behavior, so a rule that exists and was missed reads as
   absent. Then ask what adopting it would stop the user seeing or approving.
   Much of what the report proposes is automation that cuts prompts and
   check-ins, and the user wants to stay involved, so a suggestion whose main
   effect is fewer interruptions gets declined or narrowed. A narrowed version
   is an offer, per `rule-maintenance.md`'s *Offer a new mechanism before
   automating it*.
8. **Write `usage-data/insights-synthesis-<date>.md`.** Lead with coverage and any
   missing layer. Separate measurement from inference. Where a finding needs
   transcripts to diagnose, state the date it expires — that is the only class of
   item here that cannot wait.

### Reading notes that keep biting

**The report's date range overstates its coverage.** It shows the span of session
*start* times, and a long-lived session resumed weeks later keeps its original
start date while its transcript stays fresh. The 2026-09-09 report claimed
2026-05-01 to 2026-09-09 on the strength of three such survivors; the real window
opened 2026-08-10.

**Total hours is not working time.** Sessions are left open across days. In the
2026-09-09 data the longest single session held 20% of all recorded minutes and
the top ten held 41%, against a 161-minute median and a 300-minute mean. Cite the
median, or cite messages and commits.

**"Command Failed" is mostly not failure.** It counts every non-zero exit, so a
red test run and a grep that matched nothing land beside a genuine mistake. In the
2026-11-19 window those two made up nearly half of it, and guard blocks about
1 per 1,000 tool calls. Read `command-failure-report.py` before reading the rate.

### Exit status

- `0` Report produced.
- `1` No session JSON found under the target directory.

## `command-failure-report.py`

Split the Bash errors `/insights` counts as "Command Failed" by what produced
them: a guard hook's block, a rejection, or a non-zero exit, tallied by command
and exit code.

```
./scripts/command-failure-report.py [projects-dir]
```

`session-meta` records only a count per category, so this reads the transcripts
themselves. They rotate on the same schedule as the cache, so it covers the same
month, and it belongs to step 5 of the synthesis procedure above. Read-only. It
prints counts and command heads, never transcript text.

### Exit status

- `0` Report produced.
- `1` No transcripts touched since `WINDOW_START`.

## `run-tests.sh`

Find and run every test suite in the repo.

```
./scripts/run-tests.sh [--list]
```

The single entry point [ADR 0008](../docs/adr/0008-testing-convention-for-hooks-and-scripts.md)
decides on. Its ratchet — a Tier 1 or Tier 2 unit gains cases in the same change
that touches it — needs one command proving the rest still passes, and this is
it. `--list` shows what discovery found without running anything.

Needs bash, `jq` and `python3`. No `uv`, and no pytest.

### Discovery does not trust the names

Bash suites are `<topic>/test/run-<shape>.sh`. Globbing that pattern directly
would silently skip a suite whose name drifted, and a skipped suite is
indistinguishable from a passing one in the output. Both suites written after the
ADR was drafted arrived misnamed, by two different authors. So this globs every
`*/test/*.sh` and **refuses to run** when one does not match `run-*.sh`.

`globstar` is on for the same reason — without it `**` stops at the first
directory level, which hid `skills/session-handoff/tests` on the first run.

Gitignored paths are passed over, and named where they are. A vendored tree ships
its own tests, and running them reports a third party's failures as this repo's.

The predicate is *ignored* rather than *untracked*. This repo's `.gitignore` is an
allowlist — a catch-all `*` with whole subtrees re-included — so a suite written
moments ago and not yet staged is untracked, not ignored, and still runs. Keying
on tracked would stop running every new suite the moment before it is added.

That allowlist is also why nothing is dropped in silence: a path is ignored by the
*absence* of an entry rather than by one, so a new top-level directory is ignored
because nobody allowlisted it, not because anybody judged it foreign. Whatever was
passed over is listed in the run summary and under `--list`.

Outside a git repo nothing is ignored and every candidate stands, which is the
case the suite's own fixtures run in.

### Exit status is a suite's own

No suite is piped. Output goes straight through and `$?` is read immediately,
because a filtered suite whose status comes from the filter is the trap
`tool-and-shell-safety.md` warns about, and a test runner is the worst place to
fall into it. A missing interpreter is refused rather than skipped: a skipped
suite still leaves a green summary.

### Exit status

- `0` Every suite passed.
- `1` A suite failed, no suites were found, or an interpreter is missing.
- `2` A file in a test directory is not named `run-*.sh`.

## `measure-claude-dir-writes.sh`

Report how often a Bash command writes to a `.claude/` path, and whether that
traffic is repetitive.

```
./scripts/measure-claude-dir-writes.sh [--exclude-session <id>]
```

`.claude/` is a protected path, so a write there prompts however the allow list
is written — only `bypassPermissions` or a `PermissionRequest` hook reaches it
(see `rules/settings.md`). This exists to decide whether such a hook is worth
building for Bash, which means allowlisting command shapes, which pays off only
on repetitive traffic. So the distinct-strings line decides the question and the
volume does not.

Pass the current session's id to leave it out. A session spent probing
permissions writes to `.claude/` far more than a working one, and including it
inflates the very rate being measured.

### What it counts, and what it can't

Only write verbs (`rm`, `mv`, `cp`, `touch`, `mkdir`, …) and shell redirects
into a `.claude/` path — reads via `rtk read` or `rtk grep` are allow-listed and
never gated, so counting them would swamp the total. The verb list is
deliberately generous, because over-counting argues *for* building the hook;
a small or unrepetitive result is the trustworthy direction.

It cannot tell whether any command actually prompted. A transcript records the
command, not the permission outcome, and an auto-allowed call is byte-identical
to an approved one — so the write count is an upper bound on prompts. The
roughly-30-day retention window noted under `usage-report.sh` applies here too,
making this a current rate rather than a lifetime total. Concurrent sessions in
other projects are writing transcripts while it runs, so consecutive runs can
differ by a write or two.

### Exit status

- `0` Report produced, including when nothing matched.
- `1` `jq` missing, or no transcript directory.
- `2` Unknown argument.

## `rules-floor.sh`

Report the size of the always-loaded rule set, so growth is visible before it
needs a trimming pass.

```
./scripts/rules-floor.sh [--record]
```

Prints every always-loaded rule file with its byte count and share of the
total, then the delta against a recorded baseline. Rules from the private
companion repo (`rules/private/`) are reported in a separate block — they load
too, but they aren't this repo's to trim.

The set is derived, not hard-coded: a `rules/*.md` counts as always-loaded when
`settings.json`'s `claudeMdExcludes` doesn't match it and it carries no
`paths:` frontmatter, the two mechanisms described in
[`rules/rule-maintenance.md`](../rules/rule-maintenance.md)'s "How rules load".
Excluding or path-scoping a new file needs no change here.

### Bytes are a proxy — and a calibrated one

The authoritative figure is the memory-files number from `/context` in a fresh
session, which no script can reach — [ADR 0007](../docs/adr/0007-progressive-disclosure-for-rules.md)
measured its before and after that way. Use this for the trend and to see which
file is carrying the weight; confirm with `/context` around an actual pass.

The proxy has since been checked against `/context`'s per-file figures and holds
at **~3.15 bytes per token**, with the byte ranking reproducing the token
ranking. So a total here divides by ~3.15 for a token estimate. What `/context`
counts that this doesn't: `CLAUDE.md`, the auto-memory index, and any
path-scoped rule a session has pulled in by touching a matching file — so
measure in a fresh session, before opening anything, if the two are to be
compared.

### The baseline

`--record` writes the current total and today's date to
`scripts/rules-floor.baseline`, and later runs report the delta against it.
Re-record after a trimming pass, not after ordinary rule growth — the baseline
is meant to answer "how much has accumulated since the last time this was
looked at."

An absolute total can't tell you anything on its own; a rule set is as big as
it needs to be. The delta is the signal, and even then it only says *when to
look*, never *what to do* — growth is often legitimate, and the fix ranges from
compression to extraction to nothing at all.

### Exit status

- `0` always, including when `jq` is missing (it reports why and stops).

## `rules-sections.py`

Report per-`##`-section byte sizes within the always-loaded rule files — the
resolution `rules-floor.sh` doesn't give.

```
python3 scripts/rules-sections.py [file.md]
```

With no argument, lists every section at or over 1200 bytes across all
always-loaded files, largest first, so a pass can start with the heaviest. Given
one file, lists all of its sections in document order, which is the view for
deciding what to do with a specific rule.

Always-loaded is determined the same way `rules-floor.sh` determines it, so the
two agree on which files count.

### Size doesn't decide the action

A heavy section may be all directive (leave it), restatement of its own opening
(tighten it), or a lookup table (extract it to `rules/references/` per ADR
0007's destination 4). Only reading it distinguishes those, and the measured
lesson from the 2026-08-10 pass is that extraction estimates run about double
what they deliver — the directive and its failure mode stay behind, and the
triggered pointer costs bytes back.

### Exit status

- `0` on a report, non-zero only on an unreadable path.

## `check-prerequisites.sh`

Verify the external prerequisites this config declares are installed.

```
./scripts/check-prerequisites.sh
```

Checks each binary in the README's [Prerequisites](../README.md#prerequisites)
ledger against `PATH`, prints `ok` or `MISSING` per entry, and prints the tier
alongside — required, load-bearing, or optional. It does not auto-install.

Only the required tier gates the exit code. That cut is what gives the middle
tier a behavior of its own: load-bearing means reported but not gated, which is
a checkable difference from the tier above rather than a matter of degree.

The three tier arrays (`REQUIRED`, `LOAD_BEARING`, `OPTIONAL`) are hard-coded to
mirror the README ledger, membership and tier both, so keep the two in sync when
either changes.

### Exit status

- `0` when every required prerequisite is present, whatever else is missing.
- `1` when a required prerequisite is missing.

## `context-usage.sh`

Report how full this session's context window is.

```
./scripts/context-usage.sh
```

`hooks/context-usage-notice.sh` reports the same figure automatically as it crosses
60, 70, 80 and 90 percent. This is the deliberate read for a moment the bands do not
cover — deep into a multi-file change at 40%, where resuming cold would already be
expensive. `rules/development-workflow.md` covers when that judgment applies.

The reading comes from `~/.claude/.context-usage/<session_id>`, which
`statusline-context-cache.sh` writes on every statusline render from the
`input_tokens`, `cache_creation_input_tokens`, `cache_read_input_tokens` and
`context_window_size` fields Claude Code passes it. Nothing hands those fields to a
hook or to a shell, so the statusline is the only source and this script is a reader,
not a measurement.

Identifying the session is the soft spot. A shell invocation is not given the session
id the way a hook is, so the script matches on the working directory the statusline
recorded and takes the most recent reading. Two sessions in one directory cannot be
told apart, and that case is reported rather than resolved silently. So is a reading
older than five minutes, which under-reports rather than over-reports because context
only grows within a session.

### Exit status

- `0` always. Reports only — it never edits and never fails.

## `statusline.sh`

The `statusLine` command in `settings.json`. It wraps `statusline-command.sh`, which
the Claude Usage app rewrites from its template on update, so local additions live here
rather than in the app's script:

- the per-session context reading, written by `statusline-context-cache.sh`
- the HEAD commit's short SHA, spliced in after the app's `⎇ <branch>` segment in the
  separator's color

Where that segment isn't rendered (switched off, or a detached HEAD) the app's output
passes through unchanged. `STATUSLINE_TEMPLATE` overrides the wrapped script's path.

### Exit status

- The wrapped script's own.

## `statusline-context-cache.sh`

Write the per-session context reading that `context-usage.sh` and
`hooks/context-usage-notice.sh` read back, from the statusline JSON on stdin.
`statusline.sh` runs it on every render. It prints nothing, so it never alters what the
statusline shows.

### Exit status

- `0` always.

## `local-allow.sh`

Review the allow entries in every project's `.claude/settings.local.json` under
`~/dev`, where "Yes, and don't ask again" puts them.

```
./scripts/local-allow.sh candidates
./scripts/local-allow.sh prune [--apply]
```

The two modes make one loop. `candidates` lists entries found in two or more
projects that user settings don't already cover, each labeled narrow or broad. You
decide which earn a user-level grant and add them to `settings.json`. `prune` then
removes the local copies the promotion now covers, along with entries that can never
fire and one-off exact commands.

The label informs the decision and doesn't make it. Recurring across projects shows
an entry keeps coming up, not that it should be granted everywhere — `python3:*`
recurs as readily as `gem list *`. [`rules/settings.md`](../rules/settings.md)'s
*What Earns a Standing Grant* is the test.

`prune` is a dry run until `--apply`, which backs each changed file up under
`~/.claude/.local-allow-backups/<timestamp>/` first. These files are gitignored, so
that backup is the only way back. Only `permissions.allow` is touched.

The coverage and broadness rules live in `hooks/lib/permission-rules.jq`, shared with
`hooks/broad-grant-notice.sh`, so the hook and this script agree on what "broad" means.

### Configuration

```
SEARCH_ROOT=...    # default $HOME/dev
USER_SETTINGS=...  # default $HOME/.claude/settings.json
BACKUP_DIR=...     # default $HOME/.claude/.local-allow-backups
MIN_PROJECTS=...   # default 2
```

### Exit status

- `0` Report produced, or prune applied.
- `2` A configured path is missing or arguments are invalid.

## `compare-settings-json.py`

Compare `HEAD:settings.json` against the working copy as parsed data, to decide
whether a diff is presentational or whether a setting actually moved.

```
./scripts/compare-settings-json.py
```

Claude Usage.app rewrites `settings.json` on Apply, reordering keys and stripping
the blank lines that group the permission arrays. A change of two or three real
settings then presents as a diff of tens of lines, and no reading by eye separates
the two. This reports every leaf-path difference, so empty output under all three
headings means the whole diff is presentational and the file can be restored from
HEAD with any intentional edit re-applied by hand.

Lists of scalars are compared as sets, because order in the permission arrays is
presentational — see the *Organizing the allow list* section of
[`rules/settings.md`](../rules/settings.md), which keeps them grouped for reading
and records that any reformatter strips the grouping. A list holding objects is
compared by index instead, since position carries meaning there.

One limit worth knowing: a leaf is a scalar or a list of scalars, so an object
emptied of every key produces no leaf and is invisible to the comparison.

### Exit status

- `0` always. Reports only — it never edits and never fails.

## `enospc-workaround.sh`

Workaround for a Claude Code preflight ENOSPC false-positive on macOS
x86_64 APFS.

Bun 1.3.14 (embedded in Claude Code ~2.1.153 through 2.1.163) has a
`statfs` alignment bug that returns `bsize=0`. Claude Code's preflight
check, which runs when a child process exits non-zero with empty stdout,
then computes `0 MB free` regardless of actual free space, kills the
process, and reports a misleading `ENOSPC` error. The trigger in practice
is any command that legitimately exits non-zero with no output — `grep`
with no match, `ls` against a missing file, &c.

The script sets an `EXIT` trap that prints a newline on any non-zero exit,
so the "empty stdout AND non-zero exit" pattern never holds. Successful
commands are unaffected.

### Usage

Source the script via `BASH_ENV` in your shell rc:

```sh
export BASH_ENV="$HOME/.claude/scripts/enospc-workaround.sh"
```

Restart Claude Code (new terminal) after adding. Remove once Claude Code
ships with Bun >= 1.3.15.

### References

- [claude-code#63877](https://github.com/anthropics/claude-code/issues/63877) — the original ENOSPC preflight bug.
- [Comment with this specific workaround](https://github.com/anthropics/claude-code/issues/63877#issuecomment-4627467164) — the Bun `bsize=0` variant on macOS x86_64 APFS.
