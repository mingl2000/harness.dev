---
name: write-adr
description: Record an architecture decision as an ADR in docs/adr/. Use when the team settles a design choice that future readers (and future Copilot sessions) can't infer from the code.
---
1. List `docs/adr/` and pick the next number (`NNNN-short-title.md`).
2. Copy the structure of `docs/adr/0000-template.md`: Status, Context, Decision, Consequences,
   Alternatives considered.
3. Keep it to one page. Record the why and the trade-offs, not the implementation.
4. If the decision is something Copilot must know in every session (for example "use the error
   helpers in X, never raise raw strings"), add a one-line pointer to it in .github/copilot-instructions.md.
