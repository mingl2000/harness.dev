---
applyTo: "**"
excludeAgent: "cloud-agent"
---
# Review focus (used by Copilot code review)
- Report correctness problems first: wrong behaviour, unhandled errors, data loss, security
  issues, broken public contracts, tests that don't assert what they claim.
- Check every new behaviour has a test, and that tests use the fixtures in tests/conftest.py.
- Flag any change to feature_list.json other than flipping `passes` to true.
- Flag hard-coded model IDs outside scripts/models.ps1, .github/copilot/settings.json and
  .github/agents/.
- Skip style and formatting: ruff owns those and CI enforces them.
