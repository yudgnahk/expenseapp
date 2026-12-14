# Parse eval

- `fixtures/amounts.json`, `fixtures/quick_text.json`: exact cases for the rule parser.
  Run by the Go tests (`backend/internal/parse`) and the Swift tests
  (`ios/Modules/Tests/OnDeviceParserTests`). Both must pass the same file.
- `cases/*.jsonl`: realistic inputs with the expected transactions, for scoring the
  rules and the LLM. One JSON object per line:
  `{"id", "kind", "text", "expected": [{"amount_minor", "currency", "category_key"}]}`.

```sh
cd backend
make eval        # rules only, free, runs in CI
make eval-llm    # real model, costs money, needs ANTHROPIC_API_KEY
```

Use made-up examples only. Never paste a real bank message or receipt with names,
account numbers or card digits.

The plan is to grow `cases/` to about 200 cases in week 1 (Vietnamese, English,
mixed, receipts, screenshots, bank notifications), then pick the model on the score.
