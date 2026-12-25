package parse

import (
	"context"
	"math/big"
	"strings"
	"time"
)

// Transaction is a validated suggestion as returned by POST /v1/parse.
type Transaction struct {
	Kind        string     `json:"kind"`
	AmountMinor int64      `json:"amount_minor"`
	Currency    string     `json:"currency"`
	OccurredAt  *time.Time `json:"occurred_at"` // nil: app uses "now"
	Merchant    string     `json:"merchant"`
	Note        string     `json:"note"`
	CategoryKey string     `json:"category_key"`
	Confidence  Confidence `json:"confidence"`
}

// Result is what the service returns for one parse request.
type Result struct {
	Transactions []Transaction `json:"transactions"`
	Source       string        `json:"source"` // "rules" or the provider name
	Usage        *Usage        `json:"-"`
}

// Service runs rules first, then the Provider, then validation.
type Service struct {
	Provider Provider
	Clock    func() time.Time
}

func (s *Service) now() time.Time {
	if s.Clock != nil {
		return s.Clock()
	}
	return time.Now()
}

func (s *Service) Parse(ctx context.Context, req Request) (Result, error) {
	if req.Now.IsZero() {
		req.Now = s.now()
	}
	if req.TimeZone == nil {
		req.TimeZone = time.UTC
	}
	// Rule path: free, instant, and enough for "cà phê 35k".
	if len(req.Images) == 0 {
		if items, ok := ruleItems(req); ok {
			txs := make([]Transaction, 0, len(items))
			for _, it := range items {
				tx := Transaction{
					Kind: "expense", AmountMinor: it.Amount.Minor, Currency: it.Amount.Currency,
					Note:       it.Description,
					Confidence: Confidence{Amount: 1, Currency: 1, Category: 0, OccurredAt: 1},
				}
				if it.DaysAgo > 0 {
					day := req.Now.In(req.TimeZone).AddDate(0, 0, -it.DaysAgo)
					tx.OccurredAt = &day
				}
				txs = append(txs, tx)
			}
			return Result{Transactions: txs, Source: "rules"}, nil
		}
	}

	sugs, usage, err := s.Provider.Extract(ctx, req)
	if err != nil {
		return Result{Usage: &usage}, err
	}
	txs := make([]Transaction, 0, len(sugs))
	for _, sg := range sugs {
		if tx, ok := Validate(sg, req); ok {
			txs = append(txs, tx)
		}
	}
	return Result{Transactions: txs, Source: s.Provider.Name(), Usage: &usage}, nil
}

// ruleItems reads typed or spoken text without an LLM. ok is false when it is unclear.
func ruleItems(req Request) (items []SpokenItem, ok bool) {
	switch req.Kind {
	case KindVoice:
		return ParseSpokenText(req.Text, req.PrimaryCurrency)
	case KindText:
		typed, ok := ParseQuickText(req.Text, req.PrimaryCurrency)
		for _, it := range typed {
			items = append(items, SpokenItem{QuickItem: it})
		}
		return items, ok
	}
	return nil, false
}

// Validate checks a model suggestion. A field that fails is cleared and its
// confidence set to 0, rather than guessed. ok is false only when the amount
// itself is unusable.
func Validate(sg Suggestion, req Request) (Transaction, bool) {
	tx := Transaction{
		Kind:       sg.Kind,
		Currency:   strings.ToUpper(strings.TrimSpace(sg.Currency)),
		Merchant:   strings.TrimSpace(sg.Merchant),
		Note:       strings.TrimSpace(sg.Note),
		Confidence: clampConfidence(sg.Confidence),
	}
	switch tx.Kind {
	case "expense", "income", "transfer":
	default:
		tx.Kind = "expense"
	}
	if !SupportedCurrency(tx.Currency) {
		tx.Currency = req.PrimaryCurrency
		tx.Confidence.Currency = 0
	}
	minor, ok := decimalToMinor(sg.Amount, tx.Currency)
	if !ok || minor <= 0 {
		return Transaction{}, false
	}
	tx.AmountMinor = minor

	tx.CategoryKey = ""
	for _, c := range req.Categories {
		if c.Key == sg.CategoryKey {
			tx.CategoryKey = c.Key
		}
	}
	if tx.CategoryKey == "" {
		tx.Confidence.Category = 0
	}

	if sg.OccurredAt != "" {
		t, err := time.Parse(time.RFC3339, sg.OccurredAt)
		if err == nil && !t.After(req.Now.Add(24*time.Hour)) {
			t = t.UTC()
			tx.OccurredAt = &t
		} else {
			tx.Confidence.OccurredAt = 0
		}
	}
	return tx, true
}

func clampConfidence(c Confidence) Confidence {
	cl := func(f float64) float64 { return min(1, max(0, f)) }
	return Confidence{cl(c.Amount), cl(c.Currency), cl(c.Category), cl(c.OccurredAt)}
}

// decimalToMinor converts "12.50" USD to 1250. It rejects more decimals than
// the currency has, because that means the model misread the amount.
func decimalToMinor(s, currency string) (int64, bool) {
	exp, ok := Exponent(currency)
	if !ok {
		return 0, false
	}
	s = strings.TrimSpace(s)
	intPart, frac, _ := strings.Cut(s, ".")
	if intPart == "" || len(frac) > exp || strings.ContainsAny(intPart+frac, "-+,eE ") {
		return 0, false
	}
	frac += strings.Repeat("0", exp-len(frac))
	n, ok := new(big.Int).SetString(intPart+frac, 10)
	if !ok || !n.IsInt64() {
		return 0, false
	}
	return n.Int64(), true
}
