# ExpenseApp

A personal expense tracker for iPhone: log spending by typing, speaking or
taking a photo, in Vietnamese or English. "ExpenseApp" is a placeholder name;
`ios/scripts/rename-app.sh` changes it once the real name is chosen.

| Folder | What it is |
|---|---|
| `ios/` | SwiftUI app (iOS 18+). XcodeGen project, local Swift package `Modules` with the code. |
| `backend/` | Go API for Cloud Run: sign-in, AI parsing, billing webhook. |
| `eval/` | Test cases for parsing, shared by the Go and Swift tests and the LLM eval. |
| `docs/` | API contract (`openapi.yaml`), decisions, and the steps only the owner can do. |

## Run it

Backend (Go 1.25+, no keys needed in dev: a fake parser stands in for the LLM):

```sh
cd backend
make test      # unit tests
make run       # API on http://localhost:8080
make token     # a dev access token for curl
make eval      # offline parse eval
```

iOS (needs a Mac with Xcode and `brew install xcodegen swiftlint`):

```sh
cd ios
cp Config/Local.xcconfig.example Config/Local.xcconfig   # add your Apple team id
xcodegen generate
open ExpenseApp.xcodeproj
```

Module tests without the app: `cd ios/Modules && swift test` (on a Mac).

## Working on it

Read [AGENTS.md](AGENTS.md) before changing anything. It has the conventions,
task size, review gates and the rules for secrets.

- What only the owner can do: [docs/manual-steps.md](docs/manual-steps.md)
- Why things are the way they are: [docs/decisions.md](docs/decisions.md)
