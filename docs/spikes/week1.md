# Week 1 spikes

What each spike answers, how it is tested, and the result. The owner runs spikes
1, 2 and 4 on an iPhone with iOS 27, following [huong-dan-iphone.md](huong-dan-iphone.md)
(Vietnamese). Spikes 3 and 6 also run in CI; spike 5 runs on the backend.

The spike screens are in Debug builds only: Settings > Developer > Week 1 spikes.
Results recorded here must not include account numbers, card digits, names or balances.

| # | Question | Pass means | If it fails | How it is tested |
|---|---|---|---|---|
| 1 | Can a Shortcuts automation run on a bank or wallet notification in iOS 27, without a prompt, with the title and body, while locked? | Runs without asking for at least 2 of the owner's banks, amount right | Transfer screenshots become the main auto path; notifications stay a later idea | iPhone only: intent `Spike: Log Bank Notification` |
| 2 | Does the Wallet "Transaction" automation give amount, merchant and card for Vietnamese cards, run in the background and write to the shared database? | Amount and merchant right, row in the main list | Apple Pay logging stays manual (share sheet) | iPhone only: intent `Spike: Log Apple Pay` |
| 3 | Does Vision OCR find the amount on receipts and transfer screenshots? | 90% of amounts right on 20 receipts + 20 screenshots | Send the image to the LLM instead | CI on 8 drawn samples (`SPIKE3` lines in the ios job summary); iPhone with real photos |
| 4 | Does vi-VN speech recognition work on device, and does it read amounts like "ba mươi lăm nghìn"? | On-device works, amounts right in most phrases | Use server recognition, or send the transcript to the LLM | iPhone only |
| 5 | Is Claude Haiku 5.5 accurate enough on 50 sentences, and what does a call cost? | Amount 98%, currency 99%, category 85% | Fix the prompt, then try Claude Sonnet 5.5 for hard cases or another provider | `eval-llm` workflow, see `eval/README.md` |
| 6 | Can the app and its intents share one GRDB database in the App Group safely (WAL, concurrent writers, first-open migration)? | No lost writes, no "database is locked" | Intents write to a file queue the app imports | CI (`SharedDatabaseTests`, `SPIKE6` line); iPhone button |

## Results

Fill in after each run. Keep it short.

| # | Date | Device / iOS | Result | Notes |
|---|---|---|---|---|
| 1 | | | | |
| 2 | | | | |
| 3 | | | | |
| 4 | | | | |
| 5 | | | | |
| 6 | | | | |

## Decisions after week 1

To fill in with the owner: which auto paths make version 1.0, and the LLM choice.
