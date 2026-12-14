# Decisions

What was decided, when, and why. Add a line when a decision changes; don't rewrite history.

| Date | Decision | Why |
|---|---|---|
| 2026-12-14 | Native iOS in SwiftUI first; Android later | Best access to iOS 27 features (App Intents, notification reading, Apple Pay). |
| 2026-12-14 | Code is written by AI agents that the owner drives and reviews | Owner's choice. Hence small tasks, review gates and this documentation. |
| 2026-12-14 | Local-first with GRDB (SQLite), not SwiftData | Works offline; explicit migrations; easy to sync later. |
| 2026-12-14 | Sync across devices waits for 1.1 | Keeps 1.0 small. The schema already has the sync columns. |
| 2026-12-14 | Go backend on Cloud Run, Singapore region, Postgres | Small, cheap, close to Vietnam. |
| 2026-12-14 | RevenueCat for subscriptions | Owner's choice, for simplicity. |
| 2026-12-14 | The owner's personal Apple Developer account | Owner's choice. |
| 2026-12-14 | App name decided by week 6; placeholder "ExpenseApp" until then | Rename with `ios/scripts/rename-app.sh`. |
| 2026-12-14 | **Not yet confirmed:** LLM is Claude Haiku 5.5 (low effort), Sonnet 5.5 as fallback | Default in config; decide after the week 1 eval. Swapping is `LLM_MODEL`, no code change. |

## Open risks

- Whether reading bank notifications on iOS 27 works without asking the user again each time. Test on a real iPhone in week 1.
