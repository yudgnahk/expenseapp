package parse

import (
	"regexp"
	"strings"
)

// QuickItem is one "<description> <amount>" entry found by the rule parser.
type QuickItem struct {
	Description string `json:"description"`
	Amount      Amount `json:"amount"`
}

// itemSeparator splits "ăn trưa 45k, grab 32k". A comma needs a space after it,
// so "1,5tr" stays one amount.
var itemSeparator = regexp.MustCompile(`,\s+|;|\n`)

// ParseQuickText handles the common short forms without an LLM call.
// ok is false when any item is unclear; the caller should then ask the LLM.
func ParseQuickText(text, defaultCurrency string) (items []QuickItem, ok bool) {
	parts := itemSeparator.Split(text, -1)
	for _, part := range parts {
		part = strings.TrimSpace(part)
		if part == "" {
			continue
		}
		ms := FindAmounts(part, defaultCurrency)
		if len(ms) != 1 || !ms[0].Explicit {
			return nil, false // no amount, a bare "50", or several numbers
		}
		m := ms[0]
		if halfAfter(part[m.End:]) {
			return nil, false // "2 củ rưỡi" is 2.5 million, not 2
		}
		desc := strings.Join(strings.Fields(part[:m.Start]+" "+part[m.End:]), " ")
		desc = strings.Trim(desc, " -:–")
		if desc == "" {
			return nil, false
		}
		items = append(items, QuickItem{Description: desc, Amount: m.Amount})
	}
	return items, len(items) > 0
}

// halfWords add half a unit to the amount before them ("6 triệu rưỡi").
var halfWords = map[string]bool{"rưỡi": true, "rưởi": true, "ruoi": true}

// halfAfter reports whether the word right after an amount is a half word.
func halfAfter(rest string) bool {
	f := strings.Fields(rest)
	return len(f) > 0 && halfWords[strings.ToLower(strings.Trim(f[0], ",.;:"))]
}
