# Git Workflow

## Safety

- Commands that throw work away (`reset --hard`, `clean -f`, `checkout .`, forced pushes) are
  stopped by a hook, because uncommitted work has no copy. Save the work first, and ask Malin before
  anything else that could lose it (`git restore <file>`, `git stash drop`).
- `--no-verify` and `--amend` are refused by the commit gate. The
  only legitimate way to skip a single hung gate is `LEFTHOOK_EXCLUDE=<gate>`, and only
  when a standalone analyze ran clean AND the staged diff has no `.dart` files — state
  both facts in the commit body.

## Parallel sessions

Another session may be running in a worktree, on another branch, or in this very checkout.

- Unexpected changes or conflicts you didn't create: **stop and ask** — don't reset, clean,
  or force-push. The other session's work counts as much as yours.
- **Stage by explicit pathspec and commit in the SAME Bash call.** Never `git add .`/`-A`
  when parallel work exists, and never leave files staged across turns — the other session's
  commit sweeps your index, and yours sweeps theirs. Re-verify the index after any gate block.
- `tasks/todo.md` belongs to whichever session is mid-plan in it. If it holds another
  session's unchecked plan, write yours to `tasks/<initiative>-plan.md` instead.
- Committing onto the other session's feature branch is fine (solo repo, merges to main
  soon); sweeping its files into your commit is not.

## When the commit itself is stuck

If the analyze gate hangs, times out, or reports findings that look wrong, the analyzer is
usually the problem rather than the code: `docs/ops/analyzer-recovery.md` has the ordered
recovery ladder (memory first, then zombies, contention, cache, and the one legitimate
bypass).
