---
name: review-change
description: Deploy stage - review the branch before (or as) a PR with the three passes in REVIEW.md (bugs and logic, security, conformance to spec/plan/policy) using read-only reviewer agents, and prepare the PR. Use when a change is ready for review.
argument-hint: "[change id or base branch]"
---
Review the current branch ($ARGUMENTS; default base origin/main). You wrote this code, so the
review is done by fresh read-only agents, and a human approves the PR: the agent that writes
never approves.

1. `./build.ps1 check` and `./sdlc.ps1 verify -Base origin/main` must pass first.
2. Read REVIEW.md. Run three passes in parallel, each on `git diff origin/main...HEAD`:
   - `reviewer` agent: pass 1, bugs and logic errors.
   - `security-reviewer` agent: pass 2, security (and `infra-reviewer` if infra/ changed).
   - `conformance-reviewer` agent: pass 3, compliance against spec.md, plan.md and the policy
     skills, plus plan drift.
3. Merge the findings using REVIEW.md's rules: Important vs Nit, at most five nits, skip
   generated code and anything CI enforces. Fix Important findings (tests first), rerun
   `./build.ps1 check`, and rerun the pass that found them.
4. Prepare the PR (do not merge): title `[<id>] <title>`, body from
   .github/pull_request_template.md with links to intent/spec/plan, the proof-of-completion
   evidence (commands and output), the review summary, and the external id. Push and open it
   only if the user asks.
