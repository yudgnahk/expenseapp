package main

import (
	"context"
	"strings"
	"testing"
	"time"

	"expenseapp/backend/internal/parse"
)

// stubProvider answers from a table and charges fixed tokens per call.
type stubProvider struct{ answers map[string][]parse.Suggestion }

func (stubProvider) Name() string { return "stub" }

func (p stubProvider) Extract(_ context.Context, req parse.Request) ([]parse.Suggestion, parse.Usage, error) {
	sugs, ok := p.answers[req.Text]
	if !ok {
		return nil, parse.Usage{Model: "stub", TokensIn: 900}, parse.ErrRefused
	}
	return sugs, parse.Usage{Model: "stub", TokensIn: 1000, TokensOut: 200}, nil
}

func sug(kind, amount, currency, category string) parse.Suggestion {
	return parse.Suggestion{Kind: kind, Amount: amount, Currency: currency, CategoryKey: category}
}

func TestRunScoresLLMCasesAndCost(t *testing.T) {
	cases := []evalCase{
		{ID: "a", Kind: "text", Text: "cà phê 35k", Expected: []expected{{35000, "VND", "coffee", ""}}},
		{ID: "b", Kind: "text", Text: "nhận lương 25tr", Expected: []expected{{25000000, "VND", "salary", "income"}}},
		{ID: "c", Kind: "text", Text: "phở 50", Expected: []expected{{50000, "VND", "food", ""}}},
		{ID: "d", Kind: "text", Text: "refused", Expected: []expected{{1, "VND", "other", ""}}},
	}
	p := stubProvider{answers: map[string][]parse.Suggestion{
		"cà phê 35k":      {sug("expense", "35000", "VND", "coffee")},
		"nhận lương 25tr": {sug("expense", "25000000", "VND", "salary")}, // wrong kind
		"phở 50":          {sug("expense", "50", "VND", "food"), sug("expense", "1000", "VND", "food")},
	}}
	cats := []parse.CategoryOption{{Key: "coffee"}, {Key: "salary"}, {Key: "food"}, {Key: "other"}}
	parser, err := llmParser(p, "provider", time.UTC, cats)
	if err != nil {
		t.Fatal(err)
	}
	rep := run(context.Background(), config{Mode: "llm", PriceIn: 0.10, PriceOut: 0.50}, cases, parser)
	s := rep.Summary

	if s.Scored != 3 || s.Fields != 3 || s.Errors != 1 || s.Refusals != 1 || s.ExtraItems != 1 {
		t.Fatalf("counts: %+v", s)
	}
	if s.AmountAcc != 0.667 || s.CategoryAcc != 1 || s.KindAcc != 0.667 {
		t.Errorf("accuracy: amount %v category %v kind %v", s.AmountAcc, s.CategoryAcc, s.KindAcc)
	}
	if s.ModelCalls != 4 || s.TokensIn != 3900 || s.TokensOut != 600 {
		t.Errorf("tokens: %+v", s)
	}
	// (3900*0.10 + 600*0.50) / 1e6 = 0.00069
	if s.CostUSD != 0.00069 || s.CostPer1000USD != 0.1725 {
		t.Errorf("cost %v, per 1000 %v", s.CostUSD, s.CostPer1000USD)
	}
	md := markdown(rep)
	for _, want := range []string{"| Amount | 66.7%", "| c | phở 50 | #0 amount 50, want 50000; 1 extra item(s) |", "kind expense, want income"} {
		if !strings.Contains(md, want) {
			t.Errorf("markdown lacks %q:\n%s", want, md)
		}
	}
}

func TestServicePathUsesRulesFirst(t *testing.T) {
	cases := []evalCase{{ID: "a", Kind: "text", Text: "cà phê 35k", Expected: []expected{{35000, "VND", "coffee", ""}}}}
	parser, err := llmParser(stubProvider{}, "service", time.UTC, nil)
	if err != nil {
		t.Fatal(err)
	}
	rep := run(context.Background(), config{Mode: "llm"}, cases, parser)
	if r := rep.Results[0]; r.Source != "rules" || rep.Summary.ModelCalls != 0 || rep.Summary.AmountAcc != 1 {
		t.Errorf("got %+v, summary %+v", r, rep.Summary)
	}
}

func TestRulesNeverWrongOnEvalCases(t *testing.T) {
	cases, err := loadCases("../../../eval/cases")
	if err != nil {
		t.Fatal(err)
	}
	if len(cases) < 50 {
		t.Errorf("%d cases, want at least 50", len(cases))
	}
	rep := run(context.Background(), config{Mode: "rules"}, cases, rulesParser)
	for _, r := range rep.Results {
		if len(r.Problems) > 0 {
			t.Errorf("%s %q: %v", r.ID, r.Text, r.Problems)
		}
	}
}
