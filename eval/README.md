# Parse eval

- `fixtures/amounts.json`, `fixtures/quick_text.json`: exact cases for the rule parser.
  Run by the Go tests (`backend/internal/parse`) and the Swift tests
  (`ios/Modules/Tests/OnDeviceParserTests`). Both must pass the same file.
- `cases/*.jsonl`: realistic inputs with the expected transactions, for scoring the
  rules and the LLM. One JSON object per line:
  `{"id", "kind", "text", "expected": [{"amount_minor", "currency", "category_key", "kind"}]}`.
  The item `kind` is `"income"` for money in and may be left out for an expense.
  `text_seed.jsonl` and `text_week1.jsonl` hold 50 typed and spoken cases: Vietnamese
  shorthand (35k, 1tr2, 2 củ, 6 triệu rưỡi), numbers in words, several items in one line,
  income, and other currencies.

```sh
cd backend
make eval        # rules only, free, runs in CI
make eval-llm    # real model, costs money, needs ANTHROPIC_API_KEY or `ant auth login`
```

`make eval-llm` sends every case to the model (`-path provider`), so the numbers
describe the model alone; `-path service` runs the rules first, as the server does.
It prints the summary, writes every case to `eval-report.json`, and reports:

- amount, currency, category and income-or-expense accuracy, against the plan's
  targets (amount 98%, currency 99%, category 85%);
- tokens in and out per call, estimated cost (`-price-in`, `-price-out`, USD per
  million tokens; the defaults are Claude Haiku 5.5's list prices) and latency.

Other flags: `-model`, `-effort`, `-md FILE` (Markdown summary), `-min-amount-acc`.
On GitHub, run the manual `eval-llm` workflow; it needs the repository secret
`ANTHROPIC_API_KEY` (docs/manual-steps.md).

Use made-up examples only. Never paste a real bank message or receipt with names,
account numbers or card digits.

Next: grow `cases/` toward about 200 cases (receipts, transfer screenshots, bank
notifications), then confirm the model on the score.
