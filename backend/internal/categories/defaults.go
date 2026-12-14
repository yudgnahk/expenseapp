// Package categories holds the default category set served by
// GET /v1/categories/defaults. The iOS app ships the same system keys in
// ios/Modules/Sources/Persistence/DefaultCategories.swift for offline first run.
package categories

type Category struct {
	SystemKey string `json:"system_key"`
	Kind      string `json:"kind"` // expense or income
	Name      string `json:"name"`
	Icon      string `json:"icon"` // SF Symbol name
	Color     string `json:"color"`
}

type entry struct {
	key, kind, vi, en, icon, color string
}

var all = []entry{
	{"food", "expense", "Ăn uống", "Food & drink", "fork.knife", "#F97316"},
	{"coffee", "expense", "Cà phê", "Coffee", "cup.and.saucer", "#A16207"},
	{"groceries", "expense", "Đi chợ", "Groceries", "cart", "#16A34A"},
	{"transport", "expense", "Di chuyển", "Transport", "car", "#2563EB"},
	{"shopping", "expense", "Mua sắm", "Shopping", "bag", "#DB2777"},
	{"bills", "expense", "Hóa đơn", "Bills", "doc.text", "#7C3AED"},
	{"housing", "expense", "Nhà ở", "Housing", "house", "#0F766E"},
	{"health", "expense", "Sức khỏe", "Health", "cross.case", "#DC2626"},
	{"entertainment", "expense", "Giải trí", "Entertainment", "film", "#9333EA"},
	{"education", "expense", "Học tập", "Education", "book", "#0284C7"},
	{"travel", "expense", "Du lịch", "Travel", "airplane", "#0891B2"},
	{"gifts", "expense", "Quà tặng", "Gifts", "gift", "#E11D48"},
	{"family", "expense", "Gia đình", "Family", "figure.2.and.child.holdinghands", "#CA8A04"},
	{"other", "expense", "Khác", "Other", "ellipsis.circle", "#6B7280"},
	{"salary", "income", "Lương", "Salary", "banknote", "#15803D"},
	{"other_income", "income", "Thu nhập khác", "Other income", "plus.circle", "#4D7C0F"},
}

// Defaults returns the default categories with names in the given language.
// Anything other than "vi…" gets English.
func Defaults(locale string) []Category {
	vi := len(locale) >= 2 && locale[:2] == "vi"
	out := make([]Category, 0, len(all))
	for _, e := range all {
		name := e.en
		if vi {
			name = e.vi
		}
		out = append(out, Category{SystemKey: e.key, Kind: e.kind, Name: name, Icon: e.icon, Color: e.color})
	}
	return out
}
