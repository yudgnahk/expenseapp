import Foundation
import GRDB

/// The schema. REVIEW GATE 4: the owner reads every line of a change here.
///
/// Never edit a migration that has shipped; add a new one.
extension AppDatabase {
    static var migrator: DatabaseMigrator {
        // Never set `eraseDatabaseOnSchemaChange`, not even in Debug: the owner's own build is a Debug build,
        // and installing one without the newest migration would erase every entry.
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1") { db in
            func syncColumns(_ t: TableDefinition) {
                t.column("created_at", .datetime).notNull()
                t.column("updated_at", .datetime).notNull()
                t.column("deleted_at", .datetime)
                t.column("version", .integer).notNull().defaults(to: 1)
            }

            try db.create(table: "categories") { t in
                t.primaryKey("id", .text)
                t.column("system_key", .text).unique()
                t.column("kind", .text).notNull()
                t.column("name", .text)
                t.column("icon", .text).notNull()
                t.column("color", .text).notNull()
                t.column("sort_order", .integer).notNull().defaults(to: 0)
                t.column("is_archived", .boolean).notNull().defaults(to: false)
                syncColumns(t)
            }

            try db.create(table: "payment_methods") { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull()
                t.column("kind", .text).notNull()
                t.column("last4", .text)
                t.column("currency", .text).notNull()
                syncColumns(t)
            }

            try db.create(table: "transactions") { t in
                t.primaryKey("id", .text)
                t.column("kind", .text).notNull()
                t.column("amount_minor", .integer).notNull()
                t.column("currency", .text).notNull()
                t.column("occurred_at", .datetime).notNull()
                t.column("time_zone", .text).notNull()
                t.column("category_id", .text).references("categories", onDelete: .setNull)
                t.column("payment_method_id", .text).references("payment_methods", onDelete: .setNull)
                t.column("merchant", .text)
                t.column("note", .text)
                t.column("source", .text).notNull()
                syncColumns(t)
                t.check(sql: "amount_minor > 0")
            }
            try db.create(index: "transactions_on_occurred_at", on: "transactions", columns: ["occurred_at"])
            try db.create(index: "transactions_on_category_id", on: "transactions", columns: ["category_id"])

            try db.create(table: "attachments") { t in
                t.primaryKey("id", .text)
                t.column("transaction_id", .text).notNull().indexed()
                    .references("transactions", onDelete: .cascade)
                t.column("kind", .text).notNull()
                t.column("file_name", .text).notNull()
                t.column("mime_type", .text).notNull()
                t.column("byte_size", .integer).notNull()
                syncColumns(t)
            }

            try db.create(table: "merchant_rules") { t in
                t.primaryKey("id", .text)
                t.column("pattern", .text).notNull().unique()
                t.column("category_id", .text).references("categories", onDelete: .setNull)
                t.column("payment_method_id", .text).references("payment_methods", onDelete: .setNull)
                t.column("hit_count", .integer).notNull().defaults(to: 0)
                syncColumns(t)
            }

            try db.create(table: "fx_rates") { t in
                t.column("base", .text).notNull()
                t.column("quote", .text).notNull()
                t.column("day", .text).notNull()
                t.column("rate", .text).notNull()
                t.column("fetched_at", .datetime).notNull()
                t.primaryKey(["base", "quote", "day"])
            }

            try db.create(table: "settings") { t in
                t.primaryKey("key", .text)
                t.column("value", .text).notNull()
                t.column("updated_at", .datetime).notNull()
            }
        }

        migrator.registerMigration("v1-seed-categories") { db in
            try DefaultCategories.seed(db)
        }

        // Notifications and Apple Pay log by themselves; see the AutoLog module.
        migrator.registerMigration("v2-auto-log") { db in
            try db.alter(table: "transactions") { t in
                // Logged by itself but not certain: the user should look.
                t.add(column: "needs_review", .boolean).notNull().defaults(to: false)
                // The app whose notification this came from.
                t.add(column: "source_app", .text)
                t.add(column: "card_last4", .text)
                // Set when this row is a second report of the same purchase. Such a row is kept so
                // the user can undo the merge, and is left out of every list and total.
                t.add(column: "merged_into_id", .text).references("transactions", onDelete: .setNull)
                // Which fields the merge copied to the other row, comma separated, for undo.
                t.add(column: "merge_filled", .text)
                t.add(column: "possible_duplicate_of_id", .text).references("transactions", onDelete: .setNull)
            }
            try db.create(index: "transactions_on_merged_into_id", on: "transactions", columns: ["merged_into_id"])

            func syncColumns(_ t: TableDefinition) {
                t.column("created_at", .datetime).notNull()
                t.column("updated_at", .datetime).notNull()
                t.column("deleted_at", .datetime)
                t.column("version", .integer).notNull().defaults(to: 1)
            }

            try db.create(table: "card_statements") { t in
                t.primaryKey("id", .text)
                t.column("payment_method_id", .text).references("payment_methods", onDelete: .setNull)
                t.column("source_app", .text)
                t.column("card_last4", .text)
                t.column("balance_minor", .integer).notNull()
                t.column("minimum_minor", .integer)
                t.column("currency", .text).notNull()
                // Days without a time or zone, yyyy-MM-dd.
                t.column("statement_day", .text)
                t.column("due_day", .text).notNull()
                // Set when repayments cover the balance, or when the user says it is paid.
                t.column("paid_at", .datetime)
                t.column("needs_review", .boolean).notNull().defaults(to: false)
                syncColumns(t)
                t.check(sql: "balance_minor >= 0")
            }
            try db.create(index: "card_statements_on_due_day", on: "card_statements", columns: ["due_day"])

            try db.create(table: "card_repayments") { t in
                t.primaryKey("id", .text)
                t.column("statement_id", .text).notNull().indexed()
                    .references("card_statements", onDelete: .cascade)
                t.column("amount_minor", .integer).notNull()
                t.column("source_app", .text)
                t.column("paid_at", .datetime).notNull()
                syncColumns(t)
                t.check(sql: "amount_minor > 0")
            }

            // Notification text, on this phone only: never synced, deleted after 30 days.
            // Notifications with a one-time code are never written here.
            try db.create(table: "notification_inbox") { t in
                t.primaryKey("id", .text)
                t.column("app", .text).notNull()
                t.column("title", .text).notNull()
                t.column("subtitle", .text).notNull()
                t.column("body", .text).notNull()
                t.column("received_at", .datetime).notNull().indexed()
                // pending, unclear, ignored, done
                t.column("state", .text).notNull()
                // Why it was ignored: promotion, notice, failedPayment, repeated, byUser.
                t.column("reason", .text)
                t.column("transaction_id", .text).references("transactions", onDelete: .setNull)
                t.column("statement_id", .text).references("card_statements", onDelete: .setNull)
            }
        }

        migrator.registerMigration("v3-budgets") { db in
            try db.create(table: "budgets") { t in
                t.primaryKey("id", .text)
                // Null: a limit for all spending. Not "set null" on delete, which would turn a category's
                // budget into that one.
                t.column("category_id", .text).references("categories", onDelete: .cascade)
                t.column("currency", .text).notNull()
                // The first month with this amount, yyyy-MM. A later change adds a row, so what earlier months
                // left over stays the same.
                t.column("from_month", .text).notNull()
                t.column("amount_minor", .integer).notNull()
                // What the month before left over is added.
                t.column("rolls_over", .boolean).notNull().defaults(to: false)
                addSyncColumns(t)
                t.check(sql: "amount_minor > 0")
            }
            // An expression, because SQLite never sees two nulls as equal.
            try db.execute(sql: """
                CREATE UNIQUE INDEX budgets_one_per_month ON budgets (ifnull(category_id, ''), currency, from_month)
                WHERE deleted_at IS NULL
                """)
        }

        migrator.registerMigration("v4-recurring") { db in
            // A cost that comes back, such as rent. It never becomes an entry by itself.
            try db.create(table: "recurring_items") { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull()
                t.column("amount_minor", .integer).notNull()
                t.column("currency", .text).notNull()
                t.column("category_id", .text).references("categories", onDelete: .setNull)
                t.column("payment_method_id", .text).references("payment_methods", onDelete: .setNull)
                // week, month or year
                t.column("unit", .text).notNull()
                t.column("every", .integer).notNull().defaults(to: 1)
                // The first day it is due, yyyy-MM-dd. Every later one is counted from here.
                t.column("start_day", .text).notNull()
                // Null: no reminder.
                t.column("remind_days_before", .integer)
                addSyncColumns(t)
                t.check(sql: "amount_minor > 0 AND every > 0")
            }
            // What the user or the app has settled about one due day. No row: still open.
            try db.create(table: "recurring_payments") { t in
                t.primaryKey("id", .text)
                t.column("item_id", .text).notNull().references("recurring_items", onDelete: .cascade)
                t.column("due_day", .text).notNull()
                // paid, skipped, or unmatched
                t.column("state", .text).notNull()
                // The entry that paid it. For unmatched: the one the user said was another payment.
                t.column("transaction_id", .text).references("transactions", onDelete: .setNull)
                addSyncColumns(t)
            }
            try db.create(indexOn: "recurring_payments", columns: ["item_id", "due_day"], options: .unique,
                          condition: Column("deleted_at") == nil)
            // One entry pays for one due day.
            try db.create(indexOn: "recurring_payments", columns: ["transaction_id"], options: .unique,
                          condition: Column("deleted_at") == nil && Column("state") == "paid")
        }

        return migrator
    }

    private static func addSyncColumns(_ t: TableDefinition) {
        t.column("created_at", .datetime).notNull()
        t.column("updated_at", .datetime).notNull()
        t.column("deleted_at", .datetime)
        t.column("version", .integer).notNull().defaults(to: 1)
    }
}
