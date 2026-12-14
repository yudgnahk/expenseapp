// Package parse turns free text (typed, spoken, OCR'd) into suggested
// transactions. Rules run first; an LLM Provider is only called when the
// rules are not confident.
//
// Money rules here are mirrored in ios/Modules/Sources/OnDeviceParser.
// Both sides are tested against the same fixtures in eval/fixtures/.
// Change both together.
package parse

import (
	"math/big"
	"regexp"
	"strings"
	"unicode"
	"unicode/utf8"
)

// Amount is a money amount in the minor unit of an ISO 4217 currency.
// VND has 0 decimals, USD/NZD have 2. Never use floats for money.
type Amount struct {
	Minor    int64  `json:"minor"`
	Currency string `json:"currency"`
}

var currencyExponent = map[string]int{
	"VND": 0, "JPY": 0, "KRW": 0,
	"USD": 2, "NZD": 2, "AUD": 2, "EUR": 2, "GBP": 2, "SGD": 2, "THB": 2, "CNY": 2,
}

// Exponent returns the number of minor-unit decimals for a supported currency.
func Exponent(code string) (int, bool) {
	e, ok := currencyExponent[strings.ToUpper(code)]
	return e, ok
}

// SupportedCurrency reports whether code is a currency the app handles.
func SupportedCurrency(code string) bool {
	_, ok := Exponent(code)
	return ok
}

// amountPattern is shared with the Swift parser (OnDeviceParser/AmountParser.swift).
// Groups: 1 prefix symbol, 2 number, 3 unit word, 4 digits after "tr", 5 currency suffix.
// Longer alternatives come first because the regex engines are leftmost-first.
const amountPattern = `(?:(nz\$|us\$|a\$|s\$|\$|€|£|¥|₫)\s?)?([0-9]+(?:[.,][0-9]+)*)(?:\s?(nghìn|nghin|ngàn|ngan|triệu|trieu|tr|củ|k)([0-9]{1,3})?)?(?:\s?(đồng|dong|vnđ|vnd|usd|nzd|aud|eur|gbp|sgd|thb|jpy|krw|cny|đ|₫))?`

var amountRe = regexp.MustCompile(`(?i)` + amountPattern)

var prefixCurrency = map[string]string{
	"$": "USD", "us$": "USD", "nz$": "NZD", "a$": "AUD", "s$": "SGD",
	"€": "EUR", "£": "GBP", "¥": "JPY", "₫": "VND",
}

var suffixCurrency = map[string]string{
	"đ": "VND", "₫": "VND", "đồng": "VND", "dong": "VND", "vnđ": "VND", "vnd": "VND",
	"usd": "USD", "nzd": "NZD", "aud": "AUD", "eur": "EUR", "gbp": "GBP",
	"sgd": "SGD", "thb": "THB", "jpy": "JPY", "krw": "KRW", "cny": "CNY",
}

var unitMultiplier = map[string]int64{
	"k": 1_000, "nghìn": 1_000, "nghin": 1_000, "ngàn": 1_000, "ngan": 1_000,
	"tr": 1_000_000, "triệu": 1_000_000, "trieu": 1_000_000, "củ": 1_000_000,
}

// Match is one amount found in a text, with its byte span in that text.
type Match struct {
	Amount Amount
	Start  int
	End    int
	// Explicit is true when the text carried a unit (k, tr…) or a currency.
	// A bare number like "50" is not explicit: the user may mean 50k.
	Explicit bool
}

// FindAmounts returns every amount in text, left to right.
func FindAmounts(text, defaultCurrency string) []Match {
	var out []Match
	for _, idx := range amountRe.FindAllStringSubmatchIndex(text, -1) {
		if m, ok := resolveMatch(text, idx, defaultCurrency); ok {
			out = append(out, m)
		}
	}
	return out
}

// ParseAmount parses a string that is exactly one amount, like "35k" or "$12.50".
func ParseAmount(s, defaultCurrency string) (Amount, bool) {
	s = strings.TrimSpace(s)
	ms := FindAmounts(s, defaultCurrency)
	if len(ms) != 1 || ms[0].Start != 0 || ms[0].End != len(s) {
		return Amount{}, false
	}
	return ms[0].Amount, true
}

func group(text string, idx []int, n int) string {
	if idx[2*n] < 0 {
		return ""
	}
	return strings.ToLower(text[idx[2*n]:idx[2*n+1]])
}

// resolveMatch validates a regex match. If the full match runs into a letter
// ("35 kem"), it retries with fewer trailing parts ("35").
func resolveMatch(text string, idx []int, defaultCurrency string) (Match, bool) {
	start := idx[0]
	if !boundaryBefore(text, start) {
		return Match{}, false
	}
	prefix, number := group(text, idx, 1), group(text, idx, 2)
	unit, tail, suffix := group(text, idx, 3), group(text, idx, 4), group(text, idx, 5)

	type candidate struct {
		end                int
		unit, tail, suffix string
	}
	cands := []candidate{{idx[1], unit, tail, suffix}}
	if suffix != "" {
		end := idx[5]
		if unit != "" {
			end = idx[7]
			if tail != "" {
				end = idx[9]
			}
		}
		cands = append(cands, candidate{end, unit, tail, ""})
	}
	if unit != "" {
		cands = append(cands, candidate{idx[5], "", "", ""})
	}
	for _, c := range cands {
		if !boundaryAfter(text, c.end) {
			continue
		}
		amt, ok := buildAmount(prefix, number, c.unit, c.tail, c.suffix, defaultCurrency)
		if !ok {
			continue
		}
		return Match{Amount: amt, Start: start, End: c.end, Explicit: prefix != "" || c.unit != "" || c.suffix != ""}, true
	}
	return Match{}, false
}

func boundaryBefore(text string, i int) bool {
	if i == 0 {
		return true
	}
	r, _ := utf8.DecodeLastRuneInString(text[:i])
	return !unicode.IsLetter(r) && !unicode.IsDigit(r)
}

func boundaryAfter(text string, i int) bool {
	if i >= len(text) {
		return true
	}
	r, _ := utf8.DecodeRuneInString(text[i:])
	return !unicode.IsLetter(r) && !unicode.IsDigit(r) && r != '$'
}

func buildAmount(prefix, number, unit, tail, suffix, defaultCurrency string) (Amount, bool) {
	currency := strings.ToUpper(defaultCurrency)
	pc, hasP := prefixCurrency[prefix]
	sc, hasS := suffixCurrency[suffix]
	switch {
	case hasP && hasS && pc != sc:
		return Amount{}, false
	case hasP:
		currency = pc
	case hasS:
		currency = sc
	}
	exp, ok := Exponent(currency)
	if !ok {
		return Amount{}, false
	}

	mant, scale, ok := parseDecimal(number)
	if !ok {
		return Amount{}, false
	}
	mult := int64(1)
	if unit != "" {
		mult = unitMultiplier[unit]
	}
	// value = mant * mult / 10^scale (+ tail for "1tr2"), in major units.
	num := new(big.Int).Mul(mant, big.NewInt(mult))
	if tail != "" {
		if mult != 1_000_000 || scale != 0 {
			return Amount{}, false // "35k2" or "1.5tr2" make no sense
		}
		t, _ := new(big.Int).SetString(tail, 10)
		t.Mul(t, pow10(6-len(tail)))
		num.Add(num, t)
	}
	num.Mul(num, pow10(exp))
	den := pow10(scale)
	q, r := new(big.Int).QuoRem(num, den, new(big.Int))
	if r.Sign() != 0 {
		if unit == "" {
			return Amount{}, false // "1.5" VND is ambiguous; let the LLM decide
		}
		// Round half up: "1.0005k" USD and similar.
		if new(big.Int).Mul(r, big.NewInt(2)).Cmp(den) >= 0 {
			q.Add(q, big.NewInt(1))
		}
	}
	if q.Sign() <= 0 || !q.IsInt64() {
		return Amount{}, false
	}
	return Amount{Minor: q.Int64(), Currency: currency}, true
}

func pow10(n int) *big.Int {
	return new(big.Int).Exp(big.NewInt(10), big.NewInt(int64(n)), nil)
}

// parseDecimal reads "1.200.000", "1,5", "1,234.56" as mantissa and decimal scale.
// One separator followed by exactly 3 digits is read as a thousands separator.
func parseDecimal(s string) (*big.Int, int, bool) {
	if len(strings.Trim(s, ".,")) > 18 {
		return nil, 0, false
	}
	lastDot, lastComma := strings.LastIndex(s, "."), strings.LastIndex(s, ",")
	decimalSep := -1
	switch {
	case lastDot >= 0 && lastComma >= 0:
		decimalSep = max(lastDot, lastComma)
	case lastDot >= 0 || lastComma >= 0:
		sep := "."
		pos := lastDot
		if lastComma >= 0 {
			sep, pos = ",", lastComma
		}
		if strings.Count(s, sep) == 1 && len(s)-pos-1 != 3 {
			decimalSep = pos
		}
	}
	intPart, frac := s, ""
	if decimalSep >= 0 {
		intPart, frac = s[:decimalSep], s[decimalSep+1:]
		if strings.ContainsAny(frac, ".,") {
			return nil, 0, false
		}
	}
	groups := strings.FieldsFunc(intPart, func(r rune) bool { return r == '.' || r == ',' })
	for i, g := range groups {
		if i > 0 && len(g) != 3 {
			return nil, 0, false
		}
	}
	digits := strings.Join(groups, "") + frac
	n, ok := new(big.Int).SetString(digits, 10)
	if !ok {
		return nil, 0, false
	}
	return n, len(frac), true
}
