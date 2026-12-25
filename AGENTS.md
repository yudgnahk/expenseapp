# Instructions for coding agents

This repo is built mostly by AI coding agents, driven and reviewed by the repo owner.
Read this file, then the AGENTS.md in the folder you work in
(`ios/AGENTS.md`, `backend/AGENTS.md`).

## The product, in one paragraph

An original iPhone expense tracker. Users log spending by text ("cà phê 35k"),
voice, receipt photo, payment screenshot, bank notification or Apple Pay.
Vietnamese and English from day one. Local-first: the app works offline;
the server only signs users in, parses what the phone can't, and handles billing.
Do not copy the look, name, copy or assets of any existing app.

## One task, one PR

- A task fits in one PR of about 400 changed lines or fewer (generated files and fixtures excluded).
- Each PR says what changed, how it was tested, and which review gate it needs (below).
- Don't mix refactors with features.
- These files are shared: only one open task may change each at a time.
  `docs/openapi.yaml`, `backend/db/migrations/*`, `ios/Modules/Sources/Persistence/Migrations.swift`,
  every `*.xcstrings`, `eval/fixtures/*`.

## Contract first

1. Change `docs/openapi.yaml`.
2. Change the Go handler; `TestRoutesMatchOpenAPI` fails if a path is missing.
3. Change the Swift types in `ios/Modules/Sources/APIClient`.

## Money, time, ids

- Money is an integer count of minor units plus an ISO 4217 code (`amount_minor`, `currency`).
  VND has 0 decimals, USD 2. Never store or compute money as a float.
- Times are stored in UTC, with the user's time zone kept beside them.
- Ids are UUIDv7, made on the device.
- Every synced table has `created_at`, `updated_at`, `deleted_at`, `version`. Deletes are soft.

## Parsing rules live in two places

`backend/internal/parse/amount.go` and `ios/Modules/Sources/OnDeviceParser/AmountParser.swift`
implement the same rules with the same regex. Both are tested against `eval/fixtures/`.
Change both in the same PR and add a fixture for the new case.
The same goes for quick text (`quicktext.go`, `QuickTextParser.swift`) and speech
(`spoken.go`, `SpokenTextParser.swift` with `SpokenAmountReader.swift`).

## Review gates

1. **CI**: `ios` and `backend` workflows pass: tests, lint, offline eval, migrations up/down/up.
   The LLM eval score must not drop (run `eval-llm` by hand when the prompt or model changes).
2. **Cross-review**: a second agent reviews the PR diff before the owner sees it.
3. **The owner runs it**: on the simulator or an iPhone, following the PR's test steps.
4. **The owner reads every line** of: database migrations, auth and tokens, App Attest,
   quota and cost caps, any data that leaves the device, Pro entitlement, account deletion.
   Code in these areas is marked `REVIEW GATE 4`.

## Secrets

- Never put a key, token or password in the repo, in a commit message, in an issue or in chat.
- The backend reads secrets from environment variables (Secret Manager in production).
  Agents only ever see the variable names in `backend/.env.example`.
- The app keeps tokens in the Keychain, never in UserDefaults, SQLite or logs.
- Never log request bodies, transaction text or images.

## Commands

| | |
|---|---|
| Backend tests | `cd backend && make test && make lint && make eval` |
| iOS module tests (Mac) | `cd ios/Modules && swift test` |
| iOS app build (Mac) | `cd ios && xcodegen generate && xcodebuild build -scheme ExpenseApp -destination "$(scripts/sim-destination.sh \| sed 's/^/platform=iOS Simulator,/')" CODE_SIGNING_ALLOWED=NO` |
| Swift lint | `cd ios && swiftlint` |
