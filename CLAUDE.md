# CLAUDE.md

Rules in `.claude/rules/` are auto-loaded; some load only when you open the code they
govern.

## Critical Rules

3. **Security validation** — PermissionValidationMixin on all repositories.
4. **Ask before deviating** from planned tasks.
5. **Plans = execute + verify** — an existing plan or spec is implemented, not re-planned,
   and its verification steps are part of it.
6. **Pushback = re-read** — a terse follow-up after "done" means something was missed.
   "No, I want X" means the request was misunderstood.
8. **A rejected plan** — ask instead of submitting it again.
9. **Learn from corrections and hard-won approaches** — see the self-improvement loop in
   workflow-discipline; the lesson and its digest line belong in the same edit.
10. **Honesty over completion** — name every gap. Malin does not read code, so a skipped
    check that is not mentioned is invisible to her.
11. **Check before "not doable"** — first check your own current tools, then search the web
    (your training data is older than the frontier). Say which you did.

12. **Promise ledgers** — `docs/loften/{hushallet,veckomenyn,startskarmen,naringen,receptsidan,inloggning,lagningslaget,hem,kokbocker,mersocialt,formularet,utseende}.md`
    hold every decision Malin made for a surface, one row each, status BYGGT (with
    evidence), DELVIS, EJ BYGGT, EJ BEVISAT or SKIPPAD (with the decision). A part of one
    of these surfaces is not "done" until you have read its ledger, set the status of every
    row the part touches in the same PR, and added a row for each new decision Malin takes.
    A decision to skip a row is Malin's, recorded with its source. Before a flag goes on,
    the ledger of that surface is walked end to end and its open rows reported to Malin.
    CI runs `node tools/check_loften.mjs` (run it before you push): a row needs a known
    status, a source and evidence, and SKIPPAD names Malin's decision. On a pull request it also
    fails when an open row the change names is left as it was (excuse it with a commit line
    `Loften-unchanged: ID why`), or a newly BYGGT row has no checkable proof. A change that
    departs from a row without her decision is reported, never built silently.

## Data sources (the footgun)

- `userService.currentUserProfile` → complete user data (settings, avatar, social).
- `permissionService.currentUserId` → auth and permission checks only.

Never mix them — it silently breaks settings persistence. See the `data-source-enforcer`
skill.

## Cost principles

Every feature decision considers running cost. Prefer deterministic logic — code, rules,
algorithms — over LLM calls; use an LLM only where free-text understanding or creative
generation genuinely needs one, then optimize it (prompt caching, smaller models,
batching). On Firebase, avoid unnecessary reads and writes: batch, cache, query efficiently.

## Architecture

MVVM + Repository. New code uses the project's mixins and base classes (`mixin-advisor`
skill); the layer patterns live in the `butlery-architecture` skill.

**Workflow map:** a hook stamps `docs/onboarding/workflow-map.stale` when mapped code is
edited. Before the PR, re-trace only the flows its `triggers` match, update the map's
`<script id="data">` JSON and nothing else, delete the marker, commit both.

## Commands

`flutter analyze` / `flutter run` / `flutter test test/unit/<file>_test.dart`. Always use
forward slashes in test paths. Before declaring work done, the `verify` skill runs the full
check (analyze + tests on changed files).

Before a push: `bash tools/check_before_push.sh` (commit first). To try a change in the running
app: `docs/ops/verify-app.md`.

**Work that lands through a PR** (cloud/Projects threads): after your LAST push, turn on
auto-merge (squash) and end the turn — don't sit waiting for CI. The `main: CI must be
green` ruleset still holds a red PR back. Never turn it on while commits remain to push:
the PR merges as soon as the commit already there goes green, without the rest.
- Wait 20 seconds between creating a draft PR and marking it ready, then check that the
  runs started. Within a couple of seconds of each other GitHub can cancel the real run
  instead of the draft's, and the PR stands still without an alarm; re-run what was
  cancelled (Malin 2026-12-22).
- Push once, when the work is done: every push cancels and restarts the ~17 min CI run.
- Don't regenerate `docs/design-migration/census.md` in a PR; the nightly job does.
- A PR that changes only documentation (`scripts/ci_docs_only.sh` decides) skips the heavy jobs but still reports the required checks, so it goes green on its own. Markdown that tests read (`assets/`, `test/`, `lib/`, `functions/`) counts as code.

## Agents

**Before filing any review finding, check `.claude/rules/accepted-deviations.md`** — those
calls are decided, and the full reasoning is in `docs/architecture/ACCEPTED_DEVIATIONS.md`,
which the commit gate names when it blocks. Point review agents at it too.

- **Explore (cheap model) does the reading** — searches, CI/test logs and any file
  that is long go to an Explore agent that returns the conclusion; this thread keeps
  decisions and edits. A hook reminds you on big reads. A reviewer re-run opens only the
  files the gate lists as unproven.
- **opus-builder** — a thread not running on Opus hands it the plan and every edit in the
  Opus areas of `model-choice.md`, instead of stopping or asking for an Opus thread.
- **debugger** — strongly recommended for any bug, error, test failure, or unexpected behavior.
- **Commit-gated specialists** — a `.dart` or `functions/src` diff needs a passing review by
  the specialists its files match (`.claude/shared-plugin.json → reviewGates`). The gate
  names the agent and the files still to read. Over three files: one agent, several turns,
  never several agents at once.
- **Review rounds** (Malin 2026-12-21) — finish the change, stage it, then review once. After
  a fix, only the changed files are read again, by the same agent. Ordinary code gets one
  review and one re-check; if that still blocks, redo the part from its cause or ask Malin.
  Medium and Low findings never start a round. Security, sign-in, personal data, rules,
  server functions, allergens and anything that deletes data have no cap.
- **On request** — uiux-designer, performance-optimizer, flutter-developer, e2e-test-specialist.

Knowledge files (`<agent>.knowledge.md`) hold principles and are rewritten; the dated record
goes to the append-only `<agent>.knowledge.archive.md`.
