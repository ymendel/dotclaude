# Project Notes

Some projects maintain long-running notes that don't belong in code, commit messages, memory, or session handoffs: cleanup-debt lists for an MVP, drafted feedback to upstream projects, lessons to roll back into a template the project was derived from. These notes outlive any single session, get appended across many sessions, and serve audiences different from the current commit reader.

This rule covers the *recognition* habit — noticing mid-work that something just learned is filing-worthy, and acting on it before it evaporates. Structural conventions and the production workflow live in the `project-notes` skill. The destinations themselves are project-specific config (see *Project configuration* below).

## When to file

Concrete triggers — act on these without waiting to be asked:

- **An upstream gap or limitation surfaced** during real work and needed working around (a gem's missing pathway, a service's surprising behavior, a framework's silent no-op, an API's undocumented quirk). The reproduction and the workaround are vivid in working memory right now. In a week they won't be.
- **A workaround was shipped that should be reverted when the upstream gap closes.** Capture the workaround, the gap it routes around, and the concrete condition under which the workaround can go away. Without this, the workaround becomes load-bearing forever.
- **A surprising setup or configuration step** had to be discovered the hard way — a multi-buildpack ordering, an env-aware credentials gotcha, an undocumented flag, a buildpack/dependency interaction. The next person setting this up (a teammate, a future self, a stranger spinning up the template) needs to know.
- **A debt was consciously deferred** with a clear *when to revisit* trigger (when the second deploy target is added; when the multi-dev collision bites in practice; when user count crosses N). The deferral is fine, losing track of it isn't.
- **A lesson generalizes beyond this project** — a default that bit, a gotcha the upstream template ships, anything that would help the next template-derived app avoid the same pit. File against the template or upstream, not this project's cleanup list.

The bar is *would this be lost if I don't file it somewhere outside the code or commit?* If the answer is no — it'll survive in a code comment, in the commit message, or because it's obvious from the diff — don't file. Over-firing dilutes the notes, under-firing loses them.

## What to do

When a trigger fires:

1. **Recognize the moment** using the list above. Don't wait for the user to prompt.
2. **Check project configuration** for declared notes destinations. Look in `CLAUDE.md`, `.claude/CLAUDE.md`, or any rule files imported from them via `@path` references. **Then read the destination files themselves**, not only the declaration naming them. A destination's name says what it collects; only its contents say whether this finding already has a home there. An existing entry may frame the same problem, hold the exact slot the finding belongs in (a candidate section awaiting instances, a proposed reference with a trap list), or record a prior decision that changes the routing. Then check the tracker, per *Check the tracker before filing anything as new* below — a destination check that passes is not evidence the finding is new.
3. **If destinations are declared and the finding fits one**: invoke the `project-notes` skill, or — if the destination and shape are obvious — file directly and mention it.
4. **If destinations are declared but the finding doesn't fit any of them**: read each candidate file before concluding that. A "doesn't fit" reported from a destination's name alone is an unverified claim about a file's contents, and it reads to the user as though the files were checked. Once the files have actually been read and the finding genuinely fits none of them, don't silently force-fit. Surface a three-way choice to the user:
    - File under the closest declared destination, naming it explicitly so the stretch is visible.
    - Declare a new destination type for this kind of finding (and append it to the existing destinations block — see step 5).
    - Skip filing for this finding.
5. **If no destinations are declared at all**: surface the recognition to the user with a one-line summary of what would be filed. Ask whether to declare destinations now or skip filing. If the user agrees, invoke the `project-notes` skill — it owns the declaration shape and the location choice (root `CLAUDE.md` vs split-pattern vs `.claude/CLAUDE.md`).

The skill carries the detail of how each step writes its output (file shape, append vs. integrate, prompts). The rule's job is recognition and routing decisions.

Failure mode the read-the-destination step prevents: a routing question gets answered from the destinations' *names* plus whatever else is at hand — git history, the code, an earlier read of one destination — and the unread destination gets ruled out. The answer arrives as a confident "this one, not that one," or worse as a manufactured "it doesn't fit anywhere," when the unread file already proposed the very thing the finding belongs to. The user then has to supply from memory what reading the file would have shown, which is the opposite of what these files exist for. This is `honesty.md`'s *Do Not Assert Absence Without Verifying* applied to the notes destinations specifically — absence in what has been read is not absence in the file.

## Check the tracker before filing anything as new

A notes destination is not the only place a finding may already live. Before filing — a note, or an issue drafted from one — search the project's open issues and open pull requests: `gh issue list` and `gh pr list`, grepping the titles. `gh pr list` includes drafts by default, and drafts are the likeliest match, since an item that sat in a note for weeks often has a draft PR by now. Both commands return 30 results unless given `--limit`, so raise it in a busy repo. An empty `gh` result is a wrapper artifact before it is an answer, and this is a check whose whole value rides on trusting a negative, so apply `RTK.md`'s empty-`gh` guidance and confirm with a `--json` call. A finding already raised as an issue or a pull request must not be filed again in the same repo: the existing one is the live artifact, visible to everyone rather than to one machine, and a second copy competes with it while aging independently.

This is easy to skip precisely because the destination check *passes*. Grepping the declared destination files and finding nothing reads as "not filed anywhere yet," which is a claim about two or three local files restated as a claim about the project — the same *Do Not Assert Absence Without Verifying* trap as the paragraph above, one scope out. Issues and pull requests are the surfaces those local files cannot see, and where a finding of any consequence is likeliest to have been raised already, often by a different session on the same day.

When an issue or pull request already covers it, say so and point at it instead of filing. When it covers only *part* of the finding, file the remainder alone and reference the existing number, so a reader lands on the live artifact rather than on the copy.

Failure mode this prevents: a finding gets filed as fresh debt while an open issue or draft PR already tracks it — often a *better* version of it, naming consequences the filing missed. Nothing errors, both copies read as correct, and the duplication surfaces only when someone happens to read both. Worse, the finding is reported to the user as a discovery, so they are asked to decide something they had already settled.

## Relation to `self-improvement.md`

Both rules watch the same broad terrain — moments mid-work where something is worth capturing — but they file different artifacts:

- `self-improvement.md` files an update to a rule or skill: the *model's defaults* were too lax, contradictory, or missing somewhere.
- This rule files a note in the project: the *codebase or its upstreams* have a gap, debt, or lesson that needs to live somewhere external to the code.

The same moment often fires both. A workaround the model fell back to during a task might be *both* a rule that should be tightened *and* an upstream limitation that should be documented for the codebase. File in both places — the audiences are different.

## Facts about the project go in the project, not in auto-memory

Things worth knowing about a project — its history, why its names are what they are, who decides what, how its pieces relate — go in the repo's own `.claude/notes/`, gitignored. Where the project has no `.claude/CLAUDE.md` yet, add a short one pointing at the notes so a later session finds them. This covers the general facts that fit none of the destinations above, not only this rule's triggers.

Claude Code's auto-memory is turned off in `settings.json` (`autoMemoryEnabled: false`), so nothing gets written to `~/.claude/projects/<encoded-path>/memory/`. A fact that genuinely has to load into every session in a project goes in that project's `.claude/CLAUDE.md`, and "write project memories" anywhere in these rules means the project's `.claude/`.

Failure mode this prevents: the knowledge lands in a store keyed to one user, one machine, and one checkout path. A second checkout, a worktree, another machine, or a renamed directory starts without it, and nothing in the repo signals that it was ever written down.

## Project configuration

This rule is general, the destinations are project-specific. A project that uses this rule declares its notes destinations somewhere always-loaded — typically `CLAUDE.md` or a rule file imported from it. See the `project-notes` skill for the destination types it understands (cleanup-debt, upstream-feedback, derived-template lessons) and the per-destination structures.

A project with no declared destinations falls through to step 5 above — the recognition still fires, but filing requires confirming a destination first.

## Failure mode this prevents

Findings that surface during real work — gotchas, gaps, deferred debt, generalizable lessons — evaporate into commit messages no one re-reads, or into model working memory which gets compacted. Without an explicit "file this" recognition, the loop is: discover, work around, ship, forget. The cost shows up later as the same discovery being made twice, as upstream feedback never reaching the project that needed it, or as a "we'll revisit it when X happens" condition that no one was watching for when X happened.
