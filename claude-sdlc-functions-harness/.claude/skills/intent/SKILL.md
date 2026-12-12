---
name: intent
description: Plan stage - capture an idea, request or problem as changes/<id>-<slug>/intent.md (a one-screen proto-spec) for the product owner to accept. Use when someone brings a new feature idea, a customer problem, or an incident that needs work.
argument-hint: "<the idea or problem, in a sentence>"
---
Turn this into an intent: $ARGUMENTS

The goal is a committed `intent.md` in hours, not weeks. Problems and outcomes, not solutions.

1. Read enough of the repo (and `docs/azure/environments.md` if it exists) to ask informed
   questions. If `sdlc/config.json` names a source-of-truth system (e.g. Azure Boards) and the
   user gives an id, read that record through its connector if one is available, and put the id
   in `external:`.
2. Interview briefly, multiple choice where you can: who has the problem and the evidence, the
   outcome that would prove it solved, affected users and systems (which Function endpoints,
   queues, schedules, downstream systems), constraints (deadlines, SLAs, data rules, things
   other teams own), and open questions. Stop when you could fill every section.
3. Create the change: `./sdlc.ps1 new '<title>' -Kind feature [-External AB#123]`, then
   `git switch -c change/<id>-<slug>` (the command prints the branch name).
4. Fill `changes/<id>-<slug>/intent.md` from the interview. Leave `status: draft` while questions
   are open; set `status: proposed` when it is ready for the product owner. Never `accepted`:
   that is the product owner's call (`./sdlc.ps1 approve <id> intent`), and a hook blocks it.
5. Commit only the intent: `git add changes/<id>-*/intent.md; git commit -m "[<id>] intent: <title>"`.
6. Tell the user who must accept it and what happens next (/spec after acceptance).
