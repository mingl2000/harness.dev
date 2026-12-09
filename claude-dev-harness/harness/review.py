"""AI code review of a git diff using the Anthropic Python SDK.

Usage:
    python -m harness.review                     # diff of working tree vs origin/main
    python -m harness.review --base main --out review.md
    git diff | python -m harness.review --stdin

Credentials: `ant auth login` on your machine, or ANTHROPIC_API_KEY (CI).
Exit code: 0 = no blocking issues, 1 = blocking issues found, 2 = usage/API error.
This is the dependency-light alternative to the claude-code-action workflow; CI can use either.
"""

from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

from harness.models import FALLBACK_CAPABLE, REVIEW_EFFORT, REVIEW_MODEL

MAX_DIFF_CHARS = 400_000  # ~100K tokens; well under the 1M context window.
BLOCKING_MARKER = "VERDICT: REQUEST_CHANGES"

SYSTEM_PROMPT = """You are a senior engineer reviewing a pull request for this repository.
Project conventions are in CLAUDE.md (included below). Review only the diff you are given.

Report, in this order, using Markdown:
## Summary
One or two sentences on what the change does.
## Blocking issues
Bugs, security problems, data loss, broken contracts, missing tests for new behaviour.
For each: `path:line`, what is wrong, and a concrete fix. Write "None." if there are none.
## Suggestions
Non-blocking improvements, at most five, most valuable first.

Be specific and brief. Do not praise. Do not restate the diff.
End with exactly one line: `VERDICT: APPROVE` or `VERDICT: REQUEST_CHANGES`
(REQUEST_CHANGES only when there is at least one blocking issue)."""


def get_diff(base: str) -> str:
    merge_base = subprocess.run(
        ["git", "merge-base", base, "HEAD"], capture_output=True, text=True, check=True
    ).stdout.strip()
    return subprocess.run(
        ["git", "diff", "--unified=5", merge_base], capture_output=True, text=True, check=True
    ).stdout


def build_user_message(diff: str, conventions: str) -> str:
    return (
        f"<conventions>\n{conventions}\n</conventions>\n\n"
        f"<diff>\n{diff}\n</diff>\n\nReview this diff."
    )


def review(diff: str, conventions: str) -> str:
    import anthropic  # imported lazily so the rest of the harness works without the SDK

    client = anthropic.Anthropic()
    user_message = build_user_message(diff, conventions)
    # Streaming avoids HTTP timeouts on long reviews; get_final_message() collects the result.
    # The beta endpoint lets Opus/Sonnet 5.5 use server-side refusal fallbacks: if a safety
    # classifier declines, the API retries on a suitable fallback model in the same call.
    if REVIEW_MODEL in FALLBACK_CAPABLE:
        with client.beta.messages.stream(
            model=REVIEW_MODEL,
            max_tokens=64000,
            system=SYSTEM_PROMPT,
            output_config={"effort": REVIEW_EFFORT},
            messages=[{"role": "user", "content": user_message}],
            betas=["server-side-fallback-2026-07-01"],
            fallbacks="default",
        ) as stream:
            message = stream.get_final_message()
    else:
        with client.beta.messages.stream(
            model=REVIEW_MODEL,
            max_tokens=64000,
            system=SYSTEM_PROMPT,
            output_config={"effort": REVIEW_EFFORT},
            messages=[{"role": "user", "content": user_message}],
        ) as stream:
            message = stream.get_final_message()

    if message.stop_reason == "refusal":
        raise RuntimeError("The model declined to review this diff.")
    text = "".join(block.text for block in message.content if block.type == "text")
    if message.stop_reason == "max_tokens":
        text += "\n\n_(review truncated at max_tokens)_"
    return text


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--base", default="origin/main", help="branch to diff against")
    parser.add_argument("--stdin", action="store_true", help="read the diff from stdin")
    parser.add_argument("--out", help="also write the review to this file")
    args = parser.parse_args(argv)

    diff = sys.stdin.read() if args.stdin else get_diff(args.base)
    if not diff.strip():
        print("No changes to review.")
        return 0
    if len(diff) > MAX_DIFF_CHARS:
        print(
            f"Diff is {len(diff):,} chars (limit {MAX_DIFF_CHARS:,}). "
            "Split the change or review per directory.",
            file=sys.stderr,
        )
        return 2

    claude_md = Path("CLAUDE.md")
    conventions = claude_md.read_text(encoding="utf-8") if claude_md.exists() else ""
    try:
        text = review(diff, conventions)
    except Exception as exc:  # noqa: BLE001 - surface any API/SDK failure as exit 2
        print(f"review failed: {exc}", file=sys.stderr)
        return 2

    print(text)
    if args.out:
        Path(args.out).write_text(text, encoding="utf-8")
    return 1 if BLOCKING_MARKER in text else 0


if __name__ == "__main__":
    raise SystemExit(main())
