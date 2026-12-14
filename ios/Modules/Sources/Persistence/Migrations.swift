import Foundation
import GRDB

/// The schema. REVIEW GATE 4: the owner reads every line of a change here.
///
/// Never edit a migration that has shipped; add a new one.
extension AppDatabase {
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        #if DEBUG
        // Speeds up development: a changed migration wipes the local database.
        migrator.eraseDatabaseOnSchemaChange = true
        #endif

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

        return migrator
    }
}
