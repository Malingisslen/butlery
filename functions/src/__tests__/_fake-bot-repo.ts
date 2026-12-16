/**
 * A GitHub repository in memory for the admin bot's PR tests: commits hold
 * whole file sets, a file a test did not seed is main's as the repo holds it,
 * and `log` records each write in order.
 */

import * as fs from "fs";
import * as path from "path";
import { GITHUB_APP_BOT_LOGIN, PullRequest, RepoClient } from "../admin/github-app";

export interface FakeCommit {
  parents: string[];
  tree: string;
  files: Record<string, string>;
  author: string;
  committer?: string;
  verified?: boolean;
}

export type FakePull = PullRequest & { body: string; title: string; branch: string };

export class FakeRepo implements RepoClient {
  botLogin = GITHUB_APP_BOT_LOGIN;
  refs = new Map<string, string>([["main", "m0"]]);
  commits: Map<string, FakeCommit>;
  pulls: FakePull[] = [];
  log: string[] = [];
  reads: string[] = [];
  failOn: string | null = null;
  private n = 0;

  constructor(mainFiles: Record<string, string> = {}) {
    this.commits = new Map([["m0", { parents: [], tree: "t-m0", author: "Malin", files: { ...mainFiles } }]]);
  }

  private fail(op: string) {
    if (this.failOn === op) throw new Error(`staged failure in ${op}`);
  }
  async getRefSha(branch: string) {
    this.reads.push(`getRefSha:${branch}`);
    return this.refs.get(branch) ?? null;
  }
  async getCommitTree(sha: string) {
    this.reads.push(`getCommitTree:${sha}`);
    const c = this.commits.get(sha)!;
    return { treeSha: c.tree, parents: c.parents };
  }
  async getFile(p: string, ref: string) {
    this.reads.push(`getFile:${p}`);
    this.fail(`getFile:${p}`);
    const text = this.commits.get(this.refs.get(ref) ?? ref)!.files[p] ??
      fs.readFileSync(path.resolve(__dirname, "../../..", p), "utf-8");
    return { text, blobSha: "b" };
  }
  async commitFile(args: { parent: string; baseTree: string; path: string; text: string; message: string }) {
    return this.commitFiles({ parent: args.parent, baseTree: args.baseTree, files: [{ path: args.path, text: args.text }], message: args.message });
  }
  async commitFiles(args: { parent: string; baseTree: string; files: Array<{ path: string; text: string }>; message: string }) {
    const sha = `c${++this.n}`;
    const files = { ...this.commits.get(args.parent)!.files };
    for (const f of args.files) files[f.path] = f.text;
    this.commits.set(sha, {
      parents: [args.parent], tree: `t-${sha}`, files,
      author: GITHUB_APP_BOT_LOGIN, committer: "web-flow", verified: true,
    });
    this.log.push(`commit:${args.files.map((f) => path.basename(f.path)).join("+")}`);
    return { commitSha: sha, treeSha: `t-${sha}` };
  }
  async createBotBranch(branch: string, sha: string) {
    this.fail(`createBotBranch:${branch}`);
    this.refs.set(branch, sha);
    this.log.push(`create-branch:${branch}`);
  }
  async forceUpdateBotBranch(branch: string, sha: string) {
    this.refs.set(branch, sha);
    this.log.push(`force-update:${branch}`);
  }
  async branchCommits(branch: string) {
    this.reads.push(`branchCommits:${branch}`);
    const head = this.refs.get(branch);
    const c = head ? this.commits.get(head)! : null;
    return c
      ? [{ sha: head!, authorLogin: c.author, committerLogin: c.committer ?? c.author, verified: c.verified === true }]
      : [];
  }
  async findOpenPull(branch: string) {
    this.reads.push(`findOpenPull:${branch}`);
    return this.pulls.find((p) => p.state === "open" && p.branch === branch) ?? null;
  }
  // An open PR's head follows its branch; a merged one keeps the head it was merged with.
  async getPull(n: number) {
    this.reads.push(`getPull:${n}`);
    const pull = this.pulls.find((p) => p.number === n)!;
    return { ...pull, headSha: pull.headSha ?? this.refs.get(pull.branch) ?? null };
  }
  merge(n: number) {
    const pull = this.pulls.find((p) => p.number === n)!;
    pull.state = "closed";
    pull.merged = true;
    pull.headSha = this.refs.get(pull.branch)!;
    this.refs.set("main", pull.headSha);
  }
  async createPull(args: { branch: string; title: string; body: string }) {
    const pull: FakePull = { number: 200 + this.pulls.length, url: `https://github.com/x/pull/${200 + this.pulls.length}`, state: "open", merged: false, headSha: null, ...args };
    this.pulls.push(pull);
    this.log.push(`create-pull:${args.branch}`);
    return pull;
  }
  async updatePull(n: number, args: { title: string; body: string }) {
    const pull = this.pulls.find((p) => p.number === n)!;
    Object.assign(pull, args);
    this.log.push(`update-pull:${pull.branch}`);
    return pull;
  }
  async closePull(n: number) {
    const pull = this.pulls.find((p) => p.number === n)!;
    pull.state = "closed";
    this.log.push(`close-pull:${pull.branch}`);
  }
  head(branch: string): FakeCommit {
    return this.commits.get(this.refs.get(branch)!)!;
  }
}
