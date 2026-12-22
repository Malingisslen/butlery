# Workflow Discipline

## When a plan is required

A change is "large" — and gets a written, approved plan before any Edit/Write — if it hits
any of: **2+ production files**, a new service/viewmodel/repository, an architectural or
base-class change, a "refactor"/"migrate" request, a multi-file codemod, **or any sensitive
domain** (Firestore data or rules, auth, Cloud Functions, GDPR/user data).

The sensitive-domain half applies even at a single file.

Production means code under `lib/` or `functions/src/`. Tests, generated files
(`*.g.dart`, `*.freezed.dart`, `lib/l10n/`), docs and config do **not** count — a fix plus
its test ships without ceremony. Small, obvious, single-production-file fixes ship without
ceremony too; don't gold-plate.

A gate enforces the file count and the sensitive domains; the rest is yours to notice. The
plan goes to `tasks/todo.md`; every plan ends with a
plain-language summary for Malin (rules in `.claude/plan-review-checklist.md`). If the work
starts going sideways, STOP and re-plan rather than pushing through.

## Cast stakeholders before planning

For any large change, or anything touching user/children's data, money, security, auth,
Firestore rules, release compliance or legal: run `python tools/stakeholder_router.py
--json <paths>` first and convene whatever tier it returns, then fold the conditions into
the plan as acceptance criteria. The `stakeholder-review` skill carries the procedure. An
unresolved high-stakes conflict goes to Malin *in* the plan, never buried.

## Before building new automation

A hook, scheduled routine, loop or agent earns its keep only if it passes the four-box
test (repeats ≥weekly, something auto-rejects bad output, runs end-to-end without a human
mid-run, "done" is objective) and has a named firing path. Full test in
`.claude/rules/automation-proposals.md` (loads when editing hooks/skills/workflows).

## Verification before done

- Relevant tests pass, and the diff behaves as intended versus main.
- Layout/UI changes get checked in a browser before "done".
- If the first fix fails: stop guessing. Find three similar working views, compare their
  pattern to the broken one, then fix from the working pattern.

## Self-improvement loop

After any user correction, **and** after solving a hard problem (more than one failed
attempt, or a non-obvious judgment call), add an entry to `tasks/lessons.md` and its
one-liner to the matching digest in the same edit. Corrections capture what went wrong;
the second case captures reasoning worth keeping. Routine wins don't qualify. If a lesson
should become a CLAUDE.md rule, propose it.

## Memory

Auto-memory manages the memory directory. `current-state.md` is written by the PreCompact
hook — never overwrite it with auto-memory content.

## Autonomous problem solving

A bug report, failing CI or an error pointed at: fix it (spawn the debugger agent) without
asking for help on ordinary debugging. If stuck after several attempts, write what was tried
and why it failed, then ask for direction.
