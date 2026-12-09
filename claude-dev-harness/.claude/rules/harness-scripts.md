---
paths:
  - "harness/**/*.py"
---
- Model IDs live only in harness/models.py. Import them; never hard-code a model string elsewhere.
- The Anthropic SDK is an optional dependency: import it inside functions, not at module top.
- Use current API shapes: adaptive thinking with `output_config.effort`; no `budget_tokens`,
  no `temperature`, no assistant prefill.
