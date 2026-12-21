# Model choice

Decided by Malin 2026-10-07; moved to Opus 5.6 and Sonnet 5.6 2026-12-21. The rule is to spend Opus where a wrong call is expensive and
push reading down to cheaper models.

- **The coordinator leads** on Opus 5.6 at medium effort: it decides, plans and writes
  briefs where a mistake is costly. Do not move it to a smaller model.
- **Ordinary feature threads start on Sonnet 5.6** (Malin 2026-10-11). Opus 5.6 is kept for
  the areas listed below.
- **Reading goes to Haiku 5.5.** Code searches, CI and test logs, summaries, Linear
  lookups and reading old threads or long files go to `Explore` (Haiku) or an Agent call
  with `model: haiku`. Bring back the conclusion, not the dump. Large files (patches, CI logs, long threads) are
  never read directly by the main thread.
- **Clearly scoped everyday code goes to Sonnet 5.6.** UI and tests with a precise brief
  go to a Sonnet subagent at medium effort.
- **A small fix in one file with a precise brief goes to Haiku 5.5** (outside the Opus areas
  below), and a Sonnet or Opus agent reviews its diff before it is committed.
- **Security, GDPR, Firestore rules, Cloud Functions and plans stay on Opus.** Their
  agents pin `model: opus` so they never follow a smaller main model.
- **A Sonnet thread does that Opus work through the `opus-builder` agent** (Malin
  2026-11-24). It does not stop, and it does not ask for a separate Opus thread. The
  Sonnet lead runs the stakeholder router, the plan gate, the commit
  gates and the PR. `opus-builder` writes the plan text and makes every edit in the Opus
  areas, including fixes after review. The lead does not edit those paths itself.
- **Deep analysis goes to Opus** (Malin 2026-12-21), at high effort, not to Fable.
- **Fable only when Malin asks for it.** The Fable advisor is retired (Malin 2026-12-21).
- **New or unclear requests:** Malin is not a developer. Before work starts, work out what
  she most likely means, what a developer would know that she has missed, which
  alternatives exist, and which control questions she should get. Put those questions to
  her as decision cards, at most three.
- **Context:** past about 200k tokens, wrap up and hand over in a fresh thread, with
  what must survive written to memory. No fixed number of parallel threads (Malin
  2026-12-21): builds run side by side as long as they do not touch the same area, and a
  build that would do so queues until the other one is done.
- **Reviews:** gate reviewers run one at a time on the final staged diff, only the
  specialists the files require. One helper agent at a time in a thread; parallel agents hit
  the usage limit (Malin 2026-10-11).

Each agent pins its own `model:` and `effort:` in its frontmatter; change the pin there,
not here.
