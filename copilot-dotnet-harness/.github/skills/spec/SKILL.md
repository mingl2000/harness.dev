---
name: spec
description: Turn a rough idea into a written spec by interviewing the user, then save it as SPEC.md. Use when the user wants to build something but hasn't pinned down the details.
---
Interview the user until you could write the spec without guessing.

1. Read enough of the repo to ask informed questions (what exists, what conventions apply).
2. Ask questions in small batches, multiple-choice where you can, about the parts that are not
   pinned down: users and use cases, inputs and outputs, error cases, limits, what is explicitly
   out of scope, and how we will know it works (the acceptance checks).
3. Stop asking when the answers add up to a spec. Don't ask about things you can decide from
   the code.
4. Write `SPEC.md` (or `specs/<feature>.md` if the user prefers) with these sections:
   Goal, Non-goals, Behaviour (numbered requirements), Edge cases, Acceptance checks
   (commands or observable results), Open questions.
5. Tell the user to start a fresh session (`/clear` in the CLI, or a new chat in VS Code) to build from it, so the build starts
   with a clean context and a written definition of done.
