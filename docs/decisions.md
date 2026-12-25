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
| 2026-12-23 | Every notification from the user's bank, wallet and shopping apps comes in through a Shortcuts automation, for spending as well as card statements | Owner's choice: no bank connection and no mail reading. |
| 2026-12-23 | On-device rules read notifications on every iPhone; Apple Intelligence helps where it runs. What neither can read goes to the user | The owner's iPhone 13 Pro can't run Apple Intelligence, so the rules must be complete alone. |
| 2026-12-23 | Reading notifications with the backend LLM will be a paid feature, later: separate opt-in, off by default; card and account numbers masked; one-time codes never sent; nothing kept in backend logs | Owner agreed. The app holds the conditions (`CloudReading`) and sends nothing yet. |
| 2026-12-23 | One purchase reported by two sources is merged, keeps both reports and can be undone; mixed evidence is only marked | Apple Pay and the linked bank report the same payment. Two equal purchases from one source stay two. |
| 2026-12-23 | Notification text stays on the phone for 30 days; one-time codes are never stored | Lets the user recover something left out by mistake. |
| 2026-12-25 | Setup is a guided flow in the app: Apple Pay first, then bank notifications, each ending with one test run. One shortcut serves all banks; the app works out bank, card and category | Owner asked for step-by-step instructions. iOS makes the user add, switch on and allow by hand, so the flow cuts everything else. |
| 2026-12-25 | A run with every box empty is a connection test and logs nothing; an Apple Pay run without an amount asks the user | Nothing is dropped silently. |
| 2026-12-25 | A category given to a shop is remembered on the phone (`merchant_rules`) and used for its later entries and its saved ones without a category. The edit screen has a switch for it, on by default | Auto-logged entries arrive without a category. Entries the user sorted by hand are never changed. |
| 2026-12-25 | Speech becomes text on the phone only (`DictationTranscriber`, iOS 26+). Where that is not possible the voice screen says so; it never falls back to a server | Same rule as for notifications: nothing leaves the phone without the owner's yes. Vietnamese is on Apple's on-device dictation list; `SpeechTranscriber` does not have it. |
| 2026-12-25 | Siri asks for the expense in a second turn, and an unclear amount is asked again, never guessed | Siri phrases can't hold free text. "Ba hai nghìn" can be 32 or 3 and 2 thousand. |

## Open risks

- Whether reading bank notifications on iOS 27 works without asking the user again each time. Test on a real iPhone in week 1.
- Only the HSBC statement layout was seen, in the bank app's message list. Real push texts may differ for every bank.
- What text a String parameter receives from the whole Notification variable: not documented. The four separate boxes stay as the fallback.
- Whether "Always Allow" sticks for a ready-made shortcut (one developer reported that it did not, iOS 18).
- Whether a shared iCloud link keeps the automation and this app's action after someone else adds it. Test on two iPhones.
- Whether Vietnamese speech works on the owner's iPhone, how well it hears amounts, and whether Siri knows the app's name in Vietnamese. Test on the iPhone.
- What Siri itself hears may be handled by Apple, by Siri's own rules; the app can't change or check that. The voice screen in the app does not use Siri.
