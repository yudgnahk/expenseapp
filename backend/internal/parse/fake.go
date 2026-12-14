package parse

import (
	"context"
	"strconv"
)

// FakeProvider is used in tests and when LLM_PROVIDER=fake (local dev without
// an API key). It runs the rule parser and returns low confidence, so the
// app's "needs review" paths get exercised.
type FakeProvider struct{}

func (FakeProvider) Name() string { return "fake" }

func (FakeProvider) Extract(_ context.Context, req Request) ([]Suggestion, Usage, error) {
	items, _ := ParseQuickText(req.Text, req.PrimaryCurrency)
	out := make([]Suggestion, 0, len(items))
	for _, it := range items {
		exp, _ := Exponent(it.Amount.Currency)
		out = append(out, Suggestion{
			Kind:       "expense",
			Amount:     minorToDecimal(it.Amount.Minor, exp),
			Currency:   it.Amount.Currency,
			Note:       it.Description,
			Confidence: Confidence{Amount: 0.5, Currency: 0.5, Category: 0, OccurredAt: 0.5},
		})
	}
	return out, Usage{Model: "fake"}, nil
}

func minorToDecimal(minor int64, exp int) string {
	if exp == 0 {
		return strconv.FormatInt(minor, 10)
	}
	s := strconv.FormatInt(minor, 10)
	for len(s) <= exp {
		s = "0" + s
	}
	return s[:len(s)-exp] + "." + s[len(s)-exp:]
}
