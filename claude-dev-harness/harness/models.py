"""Single source of truth for which Claude model does which job.

Change a model here (or with the env vars) and every harness script follows.
Claude Code's own models are set in .claude/settings.json and the agent files.
"""

from __future__ import annotations

import os
from typing import Literal, cast

Effort = Literal["low", "medium", "high", "xhigh", "max"]
_EFFORTS = ("low", "medium", "high", "xhigh", "max")

# Deep work: architecture, planning, hard reviews. Thinking is always on; tune with effort.
OPUS = "claude-opus-5-5"
# Everyday coding, implementation, routine reviews.
SONNET = "claude-sonnet-5-5"
# Cheap, fast: triage, summaries, commit messages, lint-style checks.
HAIKU = "claude-haiku-5-5"

REVIEW_MODEL = os.environ.get("HARNESS_REVIEW_MODEL", OPUS)
FAST_MODEL = os.environ.get("HARNESS_FAST_MODEL", HAIKU)

# Effort ("low" | "medium" | "high" | "xhigh" | "max"). Opus 5.5 and Haiku 5.5 default to
# "medium", so we set it explicitly. Raise for hard reviews, lower to save tokens.
_effort = os.environ.get("HARNESS_REVIEW_EFFORT", "high")
if _effort not in _EFFORTS:
    raise ValueError(f"HARNESS_REVIEW_EFFORT must be one of {_EFFORTS}, got {_effort!r}")
REVIEW_EFFORT: Effort = cast(Effort, _effort)

# Models that support server-side refusal fallbacks with `fallbacks="default"`.
FALLBACK_CAPABLE = {OPUS, SONNET}
