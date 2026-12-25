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
| 2026-12-25 | The app lock is optional: Face ID with a 6-digit PIN behind it, or the PIN alone. Forgetting the PIN is solved with the iPhone's passcode. It hides the screens and does not encrypt the database | Auto-logging has to keep writing while the app is locked. The PIN is stored as a salted PBKDF2 hash in the Keychain, for this device only. |
| 2026-12-25 | CSV has fixed English headers and one row per entry, with the entry's id. Import adds what is missing, brings back what was deleted and never changes an entry that is still in the app. Dates and amounts that can be read two ways are reported, not guessed | The same file can be imported twice, on any phone and in any language, without duplicates. No migration. |
| 2026-12-25 | A budget is monthly, in one currency, for one category or for all spending. Changing it applies from this month on; earlier months keep their amount | Past months, and what they left over, must not change when the amount does. |
| 2026-12-25 | A budget can add what the month before left over. Spending too much does not make the next month smaller | Easier to understand. It is a switch per budget, off by default. |
| 2026-12-25 | Debug builds no longer erase the database when its schema is unknown (`eraseDatabaseOnSchemaChange`) | The owner uses Debug builds with real entries. Installing an older branch would have erased them. |
| 2026-12-25 | A recurring cost never becomes an entry by itself. An entry pays for a due day, found by the same amount, the item's name and a date nearby, or picked by the user | Logging it on the due day and again from the bank's report would count it twice, and an unpaid bill would look paid. |
| 2026-12-25 | A bank report within 3 days of a bill the user marked paid is joined to it when it names the item, and otherwise asks | Same rule as other duplicates: join on good evidence, undo possible, ask when unsure. |
| 2026-12-25 | Widgets read a small file the app leaves for them (`WidgetData`), never the database. The database does not move, and the sideload build checks that | A move could lose entries, and a widget that opens the database can block the app. |
| 2026-12-25 | The file goes through the App Group and, as a second way, the Keychain. The "+" buttons need neither | Nobody documents what Sideloadly leaves with a free Apple ID. |
| 2026-12-25 | Widgets hide amounts while the app lock is on, unless the user turns them on for that case. Hidden amounts are not written for the widgets at all | A Lock Screen is read by anyone who picks up the phone. Proposed; the owner has not confirmed it yet. |
| 2026-12-25 | Speech becomes text on the phone only (`DictationTranscriber`, iOS 26+). Where that is not possible the voice screen says so; it never falls back to a server | Same rule as for notifications: nothing leaves the phone without the owner's yes. Vietnamese is on Apple's on-device dictation list; `SpeechTranscriber` does not have it. |
| 2026-12-25 | Siri asks for the expense in a second turn, and an unclear amount is asked again, never guessed | Siri phrases can't hold free text. "Ba hai nghìn" can be 32 or 3 and 2 thousand. |
| 2026-12-25 | Text in screenshots and receipt photos is read on the phone with Vision, then by rules; the image and its text are never stored or sent | No AI cost, works offline and without Apple Intelligence. Proposed; the owner has not confirmed it yet. |
| 2026-12-25 | Each image is read twice, at two widths; when the readings disagree on a number the user picks | Developers report dropped lines and wrong digits from Vision on real iPhones with iOS 27. |
| 2026-12-25 | The screenshot shortcut saves only one clear, new payment. Several payments, several figures, unfinished payments, top-ups and card repayments open the app and save nothing | A question is better than a wrong amount. |
| 2026-12-25 | A merged entry shows the shop as Apple Pay writes it, and no longer asks for a review when Apple Pay and the bank agree on the amount | The bank may name the payment processor and drop the spaces ("PAYOO*TIEMHOAMAI_0418"). Undoing the merge gives the bank's name back. |

## Open risks

- Whether reading bank notifications on iOS 27 works without asking the user again each time. Test on a real iPhone in week 1.
- Two layouts were seen: the HSBC statement, in the bank app's message list, and a Techcombank card purchase, on the lock screen. Real push texts may differ for every other bank.
- What text a String parameter receives from the whole Notification variable: not documented. The four separate boxes stay as the fallback.
- Whether "Always Allow" sticks for a ready-made shortcut (one developer reported that it did not, iOS 18).
- Whether a shared iCloud link keeps the automation and this app's action after someone else adds it. Test on two iPhones.
- Whether the Keychain works in a build signed by Sideloadly with a free Apple ID. Turning the lock on reads the PIN back first, so a failure shows as "could not be saved" and never locks the user out.
- Whether a widget extension runs, and gets the App Group, in a build signed by Sideloadly with a free Apple ID. Apple lists App Groups for free accounts; users of other apps report both that it works and that iOS stops the extension. Only an iPhone can tell. If it fails, "Remove App Extensions" in Sideloadly installs the app without widgets.
- Moving from the sideload build to one with an App Group (a paid account) moves the database. Entries must be copied over first; nothing does that yet.
- Whether Vietnamese speech works on the owner's iPhone, how well it hears amounts, and whether Siri knows the app's name in Vietnamese. Test on the iPhone.
- What Siri itself hears may be handled by Apple, by Siri's own rules; the app can't change or check that. The voice screen in the app does not use Siri.
- How well Vision reads real bank screens on iOS 27. The Simulator does not show the reported misreadings; only the owner's iPhone can tell.
- Whether iOS lets the screenshot shortcut bring the app to the front. If not, it asks the user to open it.
