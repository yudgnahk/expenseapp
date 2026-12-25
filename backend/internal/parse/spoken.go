package parse

import (
	"strings"
	"unicode"
)

// SpokenItem is one entry in recognised speech.
type SpokenItem struct {
	QuickItem
	DaysAgo int // 1 for "hôm qua", 2 for "hôm kia"
}

// ParseSpokenText reads what speech recognition writes for a spoken entry:
// "cà phê ba mươi lăm nghìn", "tiền nhà 5 triệu rưỡi", "ăn trưa 45 nghìn grab
// 32 nghìn". Amounts may be words or digits, and several entries may have no
// comma between them. ok is false when any part is unclear: an amount that
// people use for two values ("ba hai nghìn") is never guessed.
//
// Port of SpokenTextParser.swift and SpokenAmountReader.swift in
// ios/Modules/Sources/OnDeviceParser. Both are
// tested against eval/fixtures/spoken_text.json. Change both together.
func ParseSpokenText(text, defaultCurrency string) (items []SpokenItem, ok bool) {
	t, daysAgo := takeDay(spokenTokens(text))
	if len(t) == 0 {
		return nil, false
	}
	t[len(t)-1].ends = true

	waiting := ""
	var clause []spokenPiece
	for i := 0; i < len(t); {
		amount, next, clear := t.read(i, defaultCurrency)
		if !clear {
			return nil, false
		}
		if amount != nil {
			clause = append(clause, spokenPiece{amount: amount})
		} else {
			var words []string
			for _, tok := range t[i:next] {
				words = append(words, tok.text)
			}
			if n := len(clause); n > 0 && clause[n-1].amount == nil {
				clause[n-1].text += " " + strings.Join(words, " ")
			} else {
				clause = append(clause, spokenPiece{text: strings.Join(words, " ")})
			}
		}
		if t[next-1].ends {
			found, stillWaiting, clear := spokenEntries(clause, waiting)
			if !clear {
				return nil, false
			}
			waiting = stillWaiting
			for _, it := range found {
				items = append(items, SpokenItem{QuickItem: it, DaysAgo: daysAgo})
			}
			clause = nil
		}
		i = next
	}
	return items, len(items) > 0 && waiting == ""
}

type spokenPiece struct {
	text   string
	amount *Amount
}

// spokenEntries pairs each amount in one clause with its description. A clause
// without an amount waits for the next one.
func spokenEntries(clause []spokenPiece, waiting string) (items []QuickItem, stillWaiting string, ok bool) {
	var texts []string
	var amounts []Amount
	lastIsText := false
	if waiting != "" {
		texts, lastIsText = []string{waiting}, true
	}
	for _, p := range clause {
		if p.amount != nil {
			amounts, lastIsText = append(amounts, *p.amount), false
			continue
		}
		text := trimFillers(p.text)
		if text == "" {
			continue
		}
		if lastIsText {
			return nil, "", false // "cà phê, trà sữa 35 nghìn"
		}
		texts, lastIsText = append(texts, text), true
	}
	switch {
	case len(amounts) == 0:
		return nil, strings.Join(texts, " "), true
	case len(amounts) == 1 && len(texts) > 0:
		return []QuickItem{{Description: strings.Join(texts, " "), Amount: amounts[0]}}, "", true
	case len(texts) != len(amounts):
		return nil, "", false
	}
	for i, text := range texts {
		items = append(items, QuickItem{Description: text, Amount: amounts[i]})
	}
	return items, "", true
}

func set(words string) map[string]bool {
	m := map[string]bool{}
	for _, w := range strings.Fields(words) {
		m[w] = true
	}
	return m
}

var spokenFillers = set("hết mất tốn giá là và rồi nhé nha ạ")

func trimFillers(text string) string {
	words := strings.Fields(text)
	for len(words) > 0 && spokenFillers[strings.ToLower(words[0])] {
		words = words[1:]
	}
	for len(words) > 0 && spokenFillers[strings.ToLower(words[len(words)-1])] {
		words = words[:len(words)-1]
	}
	return strings.Trim(strings.Join(words, " "), " -:–")
}

type spokenToken struct {
	text, key string
	ends      bool // the last word of its clause
}

type tokens []spokenToken

func spokenTokens(text string) tokens {
	var t tokens
	for _, line := range strings.FieldsFunc(text, func(r rune) bool { return r == '\n' || r == ';' }) {
		for _, raw := range strings.Fields(line) {
			word := strings.Trim(raw, ",.?!:\"“”")
			ends := strings.ContainsAny(raw[len(raw)-1:], ",.?!")
			if word == "" {
				if ends && len(t) > 0 {
					t[len(t)-1].ends = true
				}
				continue
			}
			// "35k" and "45.000đ" are read like "35 k" and "45.000 đ".
			rest := strings.TrimLeft(word, "0123456789.,")
			number, unit := word[:len(word)-len(rest)], strings.ToLower(rest)
			if number != "" && (spokenScales[unit] != 0 || spokenCurrency(unit) != "") {
				t = append(t, spokenToken{number, number, false}, spokenToken{rest, unit, ends})
			} else {
				t = append(t, spokenToken{word, strings.ToLower(word), ends})
			}
		}
		if len(t) > 0 {
			t[len(t)-1].ends = true
		}
	}
	return t
}

var partsOfDay = set("hôm sáng trưa chiều tối đêm")

// takeDay takes "hôm qua" or "tối qua" out of the text.
func takeDay(t tokens) (tokens, int) {
	days := 0
	for i := 0; i+1 < len(t); {
		day := map[string]int{"qua": 1, "kia": 2}[t[i+1].key]
		if day == 0 || !partsOfDay[t[i].key] || t[i].ends {
			i++
			continue
		}
		days = day
		if t[i+1].ends && i > 0 {
			t[i-1].ends = true
		}
		t = append(t[:i], t[i+2:]...)
	}
	return t, days
}

var spokenUnits = map[string]int64{
	"một": 1, "hai": 2, "ba": 3, "bốn": 4, "năm": 5, "sáu": 6, "bảy": 7, "bẩy": 7, "tám": 8, "chín": 9,
}

// afterTen holds forms used only after a ten: "hai mươi mốt", and short for it, "hai mốt".
var afterTen = map[string]int64{"mốt": 1, "tư": 4, "lăm": 5, "nhăm": 5}

var spokenScales = map[string]int64{
	"k": 1e3, "ca": 1e3, "nghìn": 1e3, "ngàn": 1e3, "nghin": 1e3, "ngan": 1e3, "thousand": 1e3,
	"tr": 1e6, "triệu": 1e6, "trieu": 1e6, "củ": 1e6, "million": 1e6,
	"tỷ": 1e9, "tỉ": 1e9,
}

func spokenCurrency(word string) string {
	switch word {
	case "đô", "dollar", "dollars":
		return "USD"
	case "euro", "euros":
		return "EUR"
	}
	return suffixCurrency[word]
}

// dollars: "đô Úc" is another currency than "đô".
var dollars = map[string]string{"mỹ": "USD", "úc": "AUD", "sing": "SGD", "singapore": "SGD", "canada": ""}

var half = set("rưỡi rưởi")

// strayParts stand alone only when the number around them was not understood.
var strayParts = set("rưỡi rưởi mươi chục trăm nghìn ngàn nghin ngan triệu trieu tỷ tỉ thousand million")

// labels: what follows is a name, not a count: "tháng mười hai", "quận 3".
var labels = set("tháng ngày mùng mồng thứ quận lớp tầng phòng số")

// one is 1 in ten-thousandths, so "1,5 triệu" stays an integer.
const one int64 = 10_000

type spokenNumber struct {
	value    int64
	end      int
	isDigits bool
	isLoose  bool // "một trăm hai" is 120 to most, 102 to some
}

func (n spokenNumber) isWhole() bool { return n.value%one == 0 }
func (n spokenNumber) between(low, high int64) bool {
	return n.isWhole() && n.value >= low*one && n.value < high*one && !n.isLoose
}

// key is the word at j when it continues the phrase that ends just before it.
func (t tokens) key(j int) string {
	if j < len(t) && !t[j-1].ends {
		return t[j].key
	}
	return ""
}

// small reads 1 to 99 in words.
func (t tokens) small(j int) (value int64, end int, ok bool) {
	if j >= len(t) {
		return 0, 0, false
	}
	ten, end := int64(1), j+1
	if t[j].key != "mười" {
		unit := spokenUnits[t[j].key]
		if unit == 0 {
			return 0, 0, false
		}
		if last := afterTen[t.key(end)]; last != 0 && unit > 1 {
			return unit*10 + last, end + 1, true
		}
		switch t.key(end) {
		case "chục":
			return unit * 10, end + 1, true
		case "mươi":
			ten, end = unit, end+1
		default:
			return unit, end, true
		}
	}
	// "năm" after a ten is "years", or a mistake for "lăm".
	if k := t.key(end); k != "năm" && afterTen[k]+spokenUnits[k] != 0 {
		return ten*10 + afterTen[k] + spokenUnits[k], end + 1, true
	}
	return ten * 10, end, true
}

// number reads a number below 1000 in words, or one written in digits.
func (t tokens) number(i int) (spokenNumber, bool) {
	word, end := t[i].key, i+1
	var hundreds int64
	if word[0] >= '0' && word[0] <= '9' {
		mantissa, scale, ok := parseDecimal(word)
		if !ok || strings.Trim(word, "0123456789.,") != "" || scale > 4 || mantissa.Int64() >= 1e12 ||
			(len(word) > 1 && word[0] == '0' && unicode.IsDigit(rune(word[1]))) {
			return spokenNumber{}, false
		}
		value := mantissa.Int64()
		for ; scale < 4; scale++ {
			value *= 10
		}
		if t.key(end) == "chục" && value < 10*one {
			return spokenNumber{value: value * 10, end: end + 1}, true
		}
		if t.key(end) != "trăm" || value >= 10*one || value%one != 0 {
			return spokenNumber{value: value, end: end, isDigits: true}, true
		}
		hundreds = value / one
	} else {
		hundreds = spokenUnits[word]
		if t.key(end) != "trăm" || (hundreds == 0 && word != "không") {
			value, end, ok := t.small(i)
			return spokenNumber{value: value * one, end: end}, ok
		}
	}
	hundreds *= 100
	end++
	k := t.key(end)
	if half[k] {
		return spokenNumber{value: (hundreds + 50) * one, end: end + 1}, true
	}
	if k == "linh" || k == "lẻ" {
		if k = t.key(end + 1); spokenUnits[k]+afterTen[k] != 0 {
			return spokenNumber{value: (hundreds + spokenUnits[k] + afterTen[k]) * one, end: end + 2}, true
		}
	}
	if k != "" {
		if rest, next, ok := t.small(end); ok {
			return spokenNumber{value: (hundreds + rest) * one, end: next, isLoose: rest < 10}, true
		}
	}
	return spokenNumber{value: hundreds * one, end: end}, true
}

func (t tokens) startsNumber(j int) bool {
	if t.key(j) == "" {
		return false
	}
	_, ok := t.number(j)
	return ok
}

// scale reads the unit at j. "củ" is also a bulb and "ca" a shift: they count
// as a unit only at the end, or before the rest of a number.
func (t tokens) scale(j int) int64 {
	k := t.key(j)
	if after := t.key(j + 1); (k == "củ" || k == "ca") && after != "" && !half[after] && !t.startsNumber(j+1) {
		return 0
	}
	return spokenScales[k]
}

// finish returns the amount unless something still belongs to it: "12 đô rưỡi", "35 nghìn 2 ly".
func (t tokens) finish(value int64, currency string, end int) (*Amount, int, bool) {
	exp, known := currencyExponent[currency]
	k := t.key(end)
	if !known || half[k] || k == "linh" || k == "lẻ" || t.startsNumber(end) {
		return nil, 0, false
	}
	for ; exp > 0; exp-- {
		value *= 10
	}
	// Nobody pays 7 đồng: a unit was left out.
	if value <= 0 || value%one != 0 || (currency == "VND" && value < 100*one) {
		return nil, 0, false
	}
	return &Amount{Minor: value / one, Currency: currency}, end, true
}

// read returns the amount at i, or nil for plain words (a count like "hai" in
// "hai ly" is one), and where it ends. ok is false when it is unclear.
func (t tokens) read(i int, defaultCurrency string) (amount *Amount, end int, ok bool) {
	word := t[i].key
	if strayParts[word] || word == "mỗi" {
		return nil, 0, false
	}
	part, isNumber := t.number(i)
	if !isNumber {
		if ms := FindAmounts(word, defaultCurrency); len(ms) == 1 && ms[0].Explicit && ms[0].End-ms[0].Start == len(word) {
			value := ms[0].Amount.Minor // "$12.50", "1tr2"
			for exp := 4 - currencyExponent[ms[0].Amount.Currency]; exp > 0; exp-- {
				if value > 1e17 {
					return nil, 0, false
				}
				value *= 10
			}
			return t.finish(value, ms[0].Amount.Currency, i+1)
		}
		if labels[word] && t.startsNumber(i+1) {
			name, _ := t.number(i + 1)
			switch {
			case t.scale(name.end) == 0:
				return nil, name.end, true
			case word != "số":
				return nil, 0, false
			}
		}
		return nil, i + 1, true
	}

	total, end, hasUnit := part.value, part.end, false
	if step := t.scale(end); step != 0 {
		if total, end, ok = t.withUnits(part, step); !ok {
			return nil, 0, false
		}
		hasUnit = true
	}
	if k := t.key(end); spokenCurrency(k) != "" && !(k == "đồng" && t.key(end+1) == "hồ") {
		code := spokenCurrency(k)
		end++
		if k == "đô" {
			if t.key(end) == "la" {
				end++
			}
			if other, known := dollars[t.key(end)]; known {
				code, end = other, end+1
			}
		}
		if part.isLoose && !hasUnit {
			return nil, 0, false
		}
		return t.finish(total, code, end)
	}
	if hasUnit {
		return t.finish(total, defaultCurrency, end)
	}
	// "35.000" says what it is. "50" may mean 50 nghìn, and "2 ly" is a count.
	isGrouped := strings.Contains(word, ".") && total >= 1000*one
	if part.isDigits && part.isWhole() && currencyExponent[defaultCurrency] == 0 &&
		(isGrouped || (total >= 10_000*one && total%(1000*one) == 0)) {
		return t.finish(total, defaultCurrency, end)
	}
	if t.key(end) == "lần" {
		return nil, 0, false // each time, or in total?
	}
	// "cho ba 200 nghìn" is for a person; "ba hai nghìn" and "sáu trăm 35 nghìn" are not clear.
	if t.startsNumber(end) && (word != "ba" || end > i+1 || !unicode.IsDigit(rune(t[end].key[0]))) {
		return nil, 0, false
	}
	return nil, end, true
}

// withUnits adds up "một triệu hai trăm nghìn", from its first number and that number's unit.
func (t tokens) withUnits(part spokenNumber, step int64) (total int64, end int, ok bool) {
	end = part.end
	for last := int64(0); ; {
		if (last != 0 && step >= last) || part.isLoose || part.value >= 1000*one || (last != 0 && !part.isWhole()) {
			return 0, 0, false
		}
		total += part.value * step
		last, end = step, end+1
		if half[t.key(end)] {
			return total + step/2*one, end + 1, part.isWhole()
		}
		if !t.startsNumber(end) {
			return total, end, true
		}
		rest, _ := t.number(end)
		if !part.isWhole() {
			return 0, 0, false
		}
		if next := t.scale(rest.end); next != 0 {
			part, step, end = rest, next, rest.end
			continue
		}
		// The unit left out: "một triệu hai" and "một triệu hai trăm" are both 1.200.000.
		isLast := t[rest.end-1].ends
		switch {
		case last == 1e3 && rest.between(100, 1000):
			total += rest.value
		case last >= 1e6 && isLast && rest.between(1, 10):
			total += rest.value * (last / 10)
		case last >= 1e6 && isLast && rest.between(100, 1000):
			total += rest.value * (last / 1000)
		default:
			return 0, 0, false
		}
		return total, rest.end, true
	}
}
