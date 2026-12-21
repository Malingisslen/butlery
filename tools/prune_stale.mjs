#!/usr/bin/env node
// Weekly removal of finished branches and worktrees (Malin 2026-12-21: after 14
// days, automatically, merged or closed only, never unsaved work).
//
//   node prune_stale.mjs remote [--dry-run]           branches on GitHub
//   node prune_stale.mjs local <repo> [--dry-run]     worktrees + local branches
//
// Standalone on purpose: the computer runs a copy of this one file.
import { execFileSync } from 'node:child_process';
import { appendFileSync, existsSync, lstatSync, readdirSync, statSync, unlinkSync } from 'node:fs';
import { join, resolve } from 'node:path';

const REPO = process.env.GITHUB_REPOSITORY || 'Malingisslen/butlery';
const MIN_AGE_MS = 14 * 24 * 60 * 60 * 1000;
const [mode, ...rest] = process.argv.slice(2);
const dryRun = rest.includes('--dry-run');

const run = (cmd, args, cwd) =>
  execFileSync(cmd, args, { cwd, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 }).trim();
const api = (path) => JSON.parse(run('gh', ['api', path]));
const old = (date) => Date.now() - new Date(date).getTime() > MIN_AGE_MS;
const log = (line) => {
  console.log(line);
  if (process.env.PRUNE_LOG) appendFileSync(process.env.PRUNE_LOG, `${new Date().toISOString()} ${line}\n`);
};

function pages(path) {
  const all = [];
  for (let page = 1; ; page++) {
    const batch = api(`${path}${path.includes('?') ? '&' : '?'}per_page=100&page=${page}`);
    all.push(...batch);
    if (batch.length < 100) return all;
  }
}

const prs = pages(`repos/${REPO}/pulls?state=all`);
const openRefs = new Set(
  prs.filter((p) => p.state === 'open').flatMap((p) => [p.head.ref, p.base.ref]),
);
// Commits that a pull request closed more than 14 days ago ended on.
const finishedHeads = new Set(
  prs.filter((p) => p.state === 'closed' && old(p.closed_at)).map((p) => p.head.sha),
);

function pruneRemote() {
  let removed = 0;
  for (const branch of pages(`repos/${REPO}/branches`)) {
    const { name } = branch;
    const sha = branch.commit.sha;
    if (name === 'main' || branch.protected || openRefs.has(name)) continue;
    let finished = finishedHeads.has(sha);
    if (!finished) {
      const cmp = api(`repos/${REPO}/compare/main...${sha}?per_page=1`);
      finished = cmp.ahead_by === 0 && old(api(`repos/${REPO}/commits/${sha}`).commit.committer.date);
    }
    if (!finished) continue;
    if (!dryRun) {
      // Someone may have pushed since the list was read.
      if (api(`repos/${REPO}/git/ref/heads/${name}`).object.sha !== sha) continue;
      run('gh', ['api', '-X', 'DELETE', `repos/${REPO}/git/refs/heads/${name}`]);
    }
    log(`${dryRun ? 'would delete' : 'deleted'} remote branch ${name} ${sha}`);
    removed++;
  }
  log(`remote branches: ${removed}`);
}

// Ignored files that a build recreates. Any other ignored or changed file keeps
// the worktree.
const REBUILT = /(^|\/)(build|\.dart_tool|node_modules|Pods|ephemeral|\.gradle|\.symlinks|coverage)\/|(^|\/)(\.flutter-plugins(-dependencies)?|\.packages|local\.properties|GeneratedPluginRegistrant\.\w+|generated_plugin_registrant\.\w+|generated_plugins\.cmake|Generated\.xcconfig|flutter_export_environment\.sh)$/;

// Windows junctions read as links; removing them first keeps a recursive delete
// from following one out of the worktree.
function unlinkLinks(dir) {
  for (const entry of readdirSync(dir)) {
    const path = join(dir, entry);
    const stat = lstatSync(path);
    if (stat.isSymbolicLink()) unlinkSync(path);
    else if (stat.isDirectory()) unlinkLinks(path);
  }
}

function pruneLocal(repo) {
  const git = (...args) => run('git', args, repo);
  git('fetch', '--prune', '--quiet', 'origin');
  const inMain = (sha) => {
    try {
      git('merge-base', '--is-ancestor', sha, 'origin/main');
      return true;
    } catch {
      return false;
    }
  };
  const finished = (sha) =>
    finishedHeads.has(sha) || (inMain(sha) && old(git('log', '-1', '--format=%cI', sha)));

  const trees = git('worktree', 'list', '--porcelain').split(/\n\n+/).slice(1);
  let removedTrees = 0;
  for (const block of trees) {
    const field = (key) => block.match(new RegExp(`^${key} (.*)$`, 'm'))?.[1];
    const path = field('worktree');
    const sha = field('HEAD');
    const branch = field('branch')?.replace('refs/heads/', '');
    if (!path || /^locked/m.test(block) || !existsSync(path)) continue;
    if (openRefs.has(branch) || !finished(sha)) continue;
    // The index is rewritten by checkout, add and status: a fresh one means
    // someone was here recently.
    const index = resolve(path, run('git', ['rev-parse', '--git-path', 'index'], path));
    if (!old(statSync(index).mtime)) continue;
    const dirty = run('git', ['--no-optional-locks', 'status', '--porcelain', '--ignored', '--untracked-files=all'], path)
      .split('\n')
      .filter((l) => l && !(l.startsWith('!!') && REBUILT.test(l.slice(3))));
    if (dirty.length) {
      log(`kept worktree ${path}: ${dirty.length} unsaved files`);
      continue;
    }
    if (!dryRun) {
      try {
        unlinkLinks(path);
        git('worktree', 'remove', '--force', path);
      } catch (error) {
        log(`kept worktree ${path}: ${String(error.message).split('\n')[0]}`);
        continue;
      }
    }
    log(`${dryRun ? 'would remove' : 'removed'} worktree ${path} ${sha}`);
    removedTrees++;
  }

  const checkedOut = new Set(
    [...git('worktree', 'list', '--porcelain').matchAll(/^branch refs\/heads\/(.*)$/gm)].map((m) => m[1]),
  );
  let removedBranches = 0;
  for (const line of git('for-each-ref', '--format=%(refname:short) %(objectname)', 'refs/heads').split('\n')) {
    const [name, sha] = line.split(' ');
    if (!name || name === 'main' || checkedOut.has(name) || openRefs.has(name)) continue;
    if (!finished(sha)) continue;
    if (!dryRun) git('branch', '-D', name);
    log(`${dryRun ? 'would delete' : 'deleted'} local branch ${name} ${sha}`);
    removedBranches++;
  }
  log(`worktrees: ${removedTrees}, local branches: ${removedBranches}`);
}

if (mode === 'remote') pruneRemote();
else if (mode === 'local' && rest[0] && rest[0] !== '--dry-run') pruneLocal(rest[0]);
else {
  console.error('usage: prune_stale.mjs remote [--dry-run] | local <repo> [--dry-run]');
  process.exit(2);
}
