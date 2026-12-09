---
paths:
  - "tests/**/*.py"
---
- Use the `store` and `db_path` fixtures from tests/conftest.py; never write to the real tasks.json.
- One behaviour per test; name tests `test_<behaviour>` so failures read as sentences.
- Don't delete or weaken an existing assertion to make a test pass. If the behaviour really
  changed, say so explicitly in your summary.
