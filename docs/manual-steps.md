# Steps only the owner can do

Agents can't sign up for services, accept terms, pay or handle secrets. These are yours.
Tick them off as you go.

## Now (week 0)

- [ ] Choose the GitHub repo (private) and push this code. Turn on branch protection for `main` with the `backend` and `ios` checks required.
- [ ] Install Xcode (latest) and `brew install xcodegen swiftlint` on the Mac mini.
- [ ] Copy `ios/Config/Local.xcconfig.example` to `Local.xcconfig` and set `DEVELOPMENT_TEAM`.
- [ ] Apple Developer (personal account): create the App ID with the bundle id from `ios/Config/Base.xcconfig`,
      and turn on App Groups, Sign in with Apple and App Attest for it. Create the App Group.
- [ ] Run the app on your iPhone (iOS 27) once to confirm signing works.

## Week 1 (eval and spikes)

- [ ] Anthropic Console: create an API key for this project with a monthly spend limit (a few dollars is plenty for the eval).
      Add it as the GitHub secret `ANTHROPIC_API_KEY` and nowhere else: never in a file, commit, issue or chat.
      On GitHub: repository Settings > Secrets and variables > Actions > New repository secret,
      name `ANTHROPIC_API_KEY`, paste the key there. Forks and pull requests from forks can't read it.
- [ ] Run the LLM eval: Actions > eval-llm > Run workflow (defaults: `claude-haiku-5-5`, effort `low`).
      The run's summary page shows accuracy against the targets, tokens per call, estimated cost and the cases it got wrong;
      the full report is attached as the `eval-report` artifact. One run of 50 cases costs well under one US cent.
      To run it on the Mac instead: `cd backend && ant auth login` (or export `ANTHROPIC_API_KEY` in that terminal only), then `make eval-llm`.
- [ ] Give the agent made-up examples of your bank notifications and receipts for `eval/cases` (no real numbers or names).
- [ ] Confirm the LLM choice after the eval.

## Before the backend goes online (week 3)

- [ ] Google Cloud: project, billing with a budget alert, Cloud Run and Cloud SQL (Postgres) in asia-southeast1.
- [ ] Secret Manager: `JWT_SIGNING_KEY` (32+ random bytes), `ANTHROPIC_API_KEY`, `REVENUECAT_WEBHOOK_AUTH`, `DATABASE_URL`.
- [ ] A domain for the API; put it in `ios/Config/Release.xcconfig` as `API_BASE_URL`.

## Billing (week 7)

- [ ] App Store Connect: the app record, subscription group and products.
- [ ] RevenueCat: project, App Store connection, webhook to `/v1/billing/webhook` with the auth secret above.

## Before submission (weeks 8-9)

- [ ] Sentry (or similar) project, if wanted; the DSN goes in config, not code.
- [ ] Privacy policy and terms pages; App Privacy answers in App Store Connect matching `PrivacyInfo.xcprivacy`.
- [ ] Final app name, icon and screenshots.
