package parse

import (
	"context"
	"strings"
	"testing"
	"time"
)

type stubProvider struct {
	sugs  []Suggestion
	calls int
}

func (s *stubProvider) Name() string { return "stub" }
func (s *stubProvider) Extract(context.Context, Request) ([]Suggestion, Usage, error) {
	s.calls++
	return s.sugs, Usage{Model: "stub", TokensIn: 10, TokensOut: 5}, nil
}

var fixedNow = time.Date(2026, 12, 14, 12, 0, 0, 0, time.UTC)

func baseReq(text string) Request {
	return Request{
		Kind: KindText, Text: text, PrimaryCurrency: "VND", Now: fixedNow,
		Categories: []CategoryOption{{Key: "food", Name: "Ăn uống"}, {Key: "transport", Name: "Di chuyển"}},
	}
}

func TestServiceUsesRulesFirst(t *testing.T) {
	p := &stubProvider{}
	svc := &Service{Provider: p}
	res, err := svc.Parse(context.Background(), baseReq("ăn trưa 45k, grab 32k"))
	if err != nil {
		t.Fatal(err)
	}
	if p.calls != 0 || res.Source != "rules" || len(res.Transactions) != 2 {
		t.Fatalf("calls=%d res=%+v", p.calls, res)
	}
}

func TestServiceReadsSpokenAmounts(t *testing.T) {
	p := &stubProvider{}
	req := baseReq("hôm qua ăn trưa bốn mươi lăm nghìn grab ba mươi hai nghìn")
	req.Kind = KindVoice
	res, err := (&Service{Provider: p}).Parse(context.Background(), req)
	if err != nil {
		t.Fatal(err)
	}
	if p.calls != 0 || len(res.Transactions) != 2 {
		t.Fatalf("calls=%d res=%+v", p.calls, res)
	}
	first := res.Transactions[0]
	if first.AmountMinor != 45000 || first.OccurredAt == nil || first.OccurredAt.Day() != 13 {
		t.Errorf("first = %+v", first)
	}
}

func TestServiceFallsBackToProviderAndValidates(t *testing.T) {
	p := &stubProvider{sugs: []Suggestion{
		{Kind: "expense", Amount: "50000", Currency: "vnd", CategoryKey: "food", OccurredAt: "2026-12-13T19:00:00+07:00", Note: "phở",
			Confidence: Confidence{Amount: 0.9, Currency: 0.9, Category: 0.8, OccurredAt: 0.7}},
		{Kind: "expense", Amount: "12.505", Currency: "USD"},                          // too many decimals: dropped
		{Kind: "weird", Amount: "20", Currency: "XYZ", CategoryKey: "not-a-category"}, // currency reset, category cleared
		{Kind: "expense", Amount: "10000", Currency: "VND", OccurredAt: "2027-01-30T00:00:00Z"},
	}}
	svc := &Service{Provider: p}
	res, err := svc.Parse(context.Background(), baseReq("phở 50"))
	if err != nil {
		t.Fatal(err)
	}
	if p.calls != 1 || len(res.Transactions) != 3 {
		t.Fatalf("calls=%d txs=%+v", p.calls, res.Transactions)
	}
	first := res.Transactions[0]
	if first.AmountMinor != 50000 || first.Currency != "VND" || first.CategoryKey != "food" || first.OccurredAt == nil {
		t.Errorf("first = %+v", first)
	}
	second := res.Transactions[1]
	if second.Kind != "expense" || second.Currency != "VND" || second.Confidence.Currency != 0 || second.CategoryKey != "" {
		t.Errorf("second = %+v", second)
	}
	third := res.Transactions[2]
	if third.OccurredAt != nil || third.Confidence.OccurredAt != 0 {
		t.Errorf("future date should be cleared: %+v", third)
	}
}

func TestDecimalToMinor(t *testing.T) {
	cases := []struct {
		in, cur string
		want    int64
		ok      bool
	}{
		{"35000", "VND", 35000, true},
		{"12.50", "USD", 1250, true},
		{"12.5", "USD", 1250, true},
		{"12", "NZD", 1200, true},
		{"1.5", "VND", 0, false},
		{"-5", "VND", 0, false},
		{"1,000", "VND", 0, false},
		{"1e3", "VND", 0, false},
	}
	for _, c := range cases {
		got, ok := decimalToMinor(c.in, c.cur)
		if ok != c.ok || got != c.want {
			t.Errorf("%s %s: got %d %v", c.in, c.cur, got, ok)
		}
	}
}

func TestUserPromptHasDateAndCategories(t *testing.T) {
	req := baseReq("hôm qua phở 50")
	req.TimeZone, _ = time.LoadLocation("Asia/Ho_Chi_Minh")
	p := userPrompt(req)
	for _, want := range []string{"2026-12-14T19:00:00+07:00", "- food (Ăn uống)", "<input>\nhôm qua phở 50\n</input>"} {
		if !strings.Contains(p, want) {
			t.Errorf("prompt missing %q:\n%s", want, p)
		}
	}
}
