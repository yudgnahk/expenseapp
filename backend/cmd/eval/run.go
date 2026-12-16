package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"expenseapp/backend/internal/parse"
)

// Targets from the MVP plan (spike 5). The eval reports against them; only
// -min-amount-acc can fail the run.
const (
	targetAmount   = 0.98
	targetCurrency = 0.99
	targetCategory = 0.85
)

type expected struct {
	AmountMinor int64  `json:"amount_minor"`
	Currency    string `json:"currency"`
	CategoryKey string `json:"category_key"`
	Kind        string `json:"kind,omitempty"` // "" means expense
}

type evalCase struct {
	ID       string     `json:"id"`
	Kind     string     `json:"kind"`
	Text     string     `json:"text"`
	Expected []expected `json:"expected"`
}

// attempt is what one parse of one case produced.
type attempt struct {
	Transactions []parse.Transaction
	Source       string // "rules", "rules-unsure" or a provider name
	Usage        *parse.Usage
	Err          error
}

type parseFunc func(ctx context.Context, c evalCase) attempt

type config struct {
	Mode     string  `json:"mode"`
	Model    string  `json:"model,omitempty"`
	Effort   string  `json:"effort,omitempty"`
	Path     string  `json:"path,omitempty"`
	PriceIn  float64 `json:"price_in_per_mtok_usd"`
	PriceOut float64 `json:"price_out_per_mtok_usd"`
}

type caseResult struct {
	ID        string   `json:"id"`
	Kind      string   `json:"kind"`
	Text      string   `json:"text"`
	Source    string   `json:"source"`
	Scored    bool     `json:"scored"`
	Error     string   `json:"error,omitempty"`
	TokensIn  int64    `json:"tokens_in"`
	TokensOut int64    `json:"tokens_out"`
	LatencyMS int64    `json:"latency_ms"`
	Got       []got    `json:"got"`
	Problems  []string `json:"problems,omitempty"`
}

type got struct {
	Kind        string `json:"kind"`
	AmountMinor int64  `json:"amount_minor"`
	Currency    string `json:"currency"`
	CategoryKey string `json:"category_key"`
}

type summary struct {
	Mode           string  `json:"mode"`
	Model          string  `json:"model,omitempty"`
	Cases          int     `json:"cases"`
	Scored         int     `json:"scored"`
	Fields         int     `json:"fields"`
	Errors         int     `json:"errors"`
	Refusals       int     `json:"refusals"`
	AmountAcc      float64 `json:"amount_accuracy"`
	CurrencyAcc    float64 `json:"currency_accuracy"`
	CategoryAcc    float64 `json:"category_accuracy"`
	KindAcc        float64 `json:"kind_accuracy"`
	ExtraItems     int     `json:"extra_items"`
	ModelCalls     int     `json:"model_calls"`
	TokensIn       int64   `json:"tokens_in"`
	TokensOut      int64   `json:"tokens_out"`
	AvgTokensIn    float64 `json:"avg_tokens_in_per_call"`
	AvgTokensOut   float64 `json:"avg_tokens_out_per_call"`
	CostUSD        float64 `json:"cost_usd"`
	CostPer1000USD float64 `json:"cost_per_1000_calls_usd"`
	LatencyP50MS   int64   `json:"latency_p50_ms"`
	LatencyP95MS   int64   `json:"latency_p95_ms"`
}

type report struct {
	Config  config       `json:"config"`
	Summary summary      `json:"summary"`
	Results []caseResult `json:"results"`
}

func rulesParser(_ context.Context, c evalCase) attempt {
	items, ok := parse.ParseQuickText(c.Text, "VND")
	if !ok {
		return attempt{Source: "rules-unsure"}
	}
	var txs []parse.Transaction
	for _, it := range items {
		txs = append(txs, parse.Transaction{Kind: "expense", AmountMinor: it.Amount.Minor, Currency: it.Amount.Currency})
	}
	return attempt{Transactions: txs, Source: "rules"}
}

// llmParser builds a parser that calls p, either directly or behind the rule
// path as the server does.
func llmParser(p parse.Provider, path string, tz *time.Location, cats []parse.CategoryOption) (parseFunc, error) {
	request := func(c evalCase) parse.Request {
		return parse.Request{
			Kind: parse.Kind(c.Kind), Text: c.Text, Locale: "vi-VN", TimeZone: tz,
			PrimaryCurrency: "VND", Categories: cats, Now: time.Now(),
		}
	}
	switch path {
	case "provider":
		return func(ctx context.Context, c evalCase) attempt {
			req := request(c)
			sugs, usage, err := p.Extract(ctx, req)
			a := attempt{Source: p.Name(), Usage: &usage, Err: err}
			for _, sg := range sugs {
				if tx, ok := parse.Validate(sg, req); ok {
					a.Transactions = append(a.Transactions, tx)
				}
			}
			return a
		}, nil
	case "service":
		svc := &parse.Service{Provider: p}
		return func(ctx context.Context, c evalCase) attempt {
			res, err := svc.Parse(ctx, request(c))
			return attempt{Transactions: res.Transactions, Source: res.Source, Usage: res.Usage, Err: err}
		}, nil
	}
	return nil, fmt.Errorf("unknown -path %q", path)
}

func run(ctx context.Context, cfg config, cases []evalCase, parser parseFunc) report {
	rep := report{Config: cfg}
	s := summary{Mode: cfg.Mode, Model: cfg.Model, Cases: len(cases)}
	var amountOK, currencyOK, categoryOK, kindOK int
	var latencies []int64
	for _, c := range cases {
		start := time.Now()
		a := parser(ctx, c)
		r := caseResult{ID: c.ID, Kind: c.Kind, Text: c.Text, Source: a.Source, LatencyMS: time.Since(start).Milliseconds()}
		if a.Usage != nil {
			s.ModelCalls++
			latencies = append(latencies, r.LatencyMS)
			r.TokensIn, r.TokensOut = a.Usage.TokensIn, a.Usage.TokensOut
			s.TokensIn += r.TokensIn
			s.TokensOut += r.TokensOut
		}
		for _, tx := range a.Transactions {
			r.Got = append(r.Got, got{tx.Kind, tx.AmountMinor, tx.Currency, tx.CategoryKey})
		}
		switch {
		case a.Err != nil:
			s.Errors++
			if errors.Is(a.Err, parse.ErrRefused) {
				s.Refusals++
			}
			r.Error = a.Err.Error()
			r.Problems = append(r.Problems, "error: "+r.Error)
		case a.Source == "rules-unsure":
			// Rules said "not sure": fine, not scored.
		default:
			r.Scored = true
			s.Scored++
			scoreCategory := a.Source != "rules" // rules do not pick categories or kinds
			for i, want := range c.Expected {
				s.Fields++
				if i >= len(a.Transactions) {
					r.Problems = append(r.Problems, fmt.Sprintf("#%d missing, want %d %s", i, want.AmountMinor, want.Currency))
					continue
				}
				g := a.Transactions[i]
				if g.AmountMinor == want.AmountMinor {
					amountOK++
				} else {
					r.Problems = append(r.Problems, fmt.Sprintf("#%d amount %d, want %d", i, g.AmountMinor, want.AmountMinor))
				}
				if g.Currency == want.Currency {
					currencyOK++
				} else {
					r.Problems = append(r.Problems, fmt.Sprintf("#%d currency %s, want %s", i, g.Currency, want.Currency))
				}
				if !scoreCategory || g.CategoryKey == want.CategoryKey {
					categoryOK++
				} else {
					r.Problems = append(r.Problems, fmt.Sprintf("#%d category %q, want %q", i, g.CategoryKey, want.CategoryKey))
				}
				wantKind := want.Kind
				if wantKind == "" {
					wantKind = "expense"
				}
				if !scoreCategory || g.Kind == wantKind {
					kindOK++
				} else {
					r.Problems = append(r.Problems, fmt.Sprintf("#%d kind %s, want %s", i, g.Kind, wantKind))
				}
			}
			if extra := len(a.Transactions) - len(c.Expected); extra > 0 {
				s.ExtraItems += extra
				r.Problems = append(r.Problems, fmt.Sprintf("%d extra item(s)", extra))
			}
		}
		rep.Results = append(rep.Results, r)
	}
	if s.Fields > 0 {
		f := float64(s.Fields)
		s.AmountAcc = round(float64(amountOK) / f)
		s.CurrencyAcc = round(float64(currencyOK) / f)
		s.CategoryAcc = round(float64(categoryOK) / f)
		s.KindAcc = round(float64(kindOK) / f)
	}
	if s.ModelCalls > 0 {
		n := float64(s.ModelCalls)
		s.AvgTokensIn = math.Round(float64(s.TokensIn)/n*10) / 10
		s.AvgTokensOut = math.Round(float64(s.TokensOut)/n*10) / 10
		cost := (float64(s.TokensIn)*cfg.PriceIn + float64(s.TokensOut)*cfg.PriceOut) / 1e6
		s.CostUSD = math.Round(cost*1e6) / 1e6
		s.CostPer1000USD = math.Round(cost/n*1000*1e4) / 1e4
		slices.Sort(latencies)
		s.LatencyP50MS = percentile(latencies, 0.50)
		s.LatencyP95MS = percentile(latencies, 0.95)
	}
	rep.Summary = s
	return rep
}

func round(f float64) float64 { return math.Round(f*1000) / 1000 }

// percentile uses the nearest-rank method on sorted values.
func percentile(sorted []int64, p float64) int64 {
	if len(sorted) == 0 {
		return 0
	}
	i := int(math.Ceil(p*float64(len(sorted)))) - 1
	return sorted[max(0, min(i, len(sorted)-1))]
}

func markdown(rep report) string {
	s := rep.Summary
	var b strings.Builder
	title := "Parse eval: " + s.Mode
	if s.Model != "" {
		title += " (" + s.Model + ", effort " + rep.Config.Effort + ", path " + rep.Config.Path + ")"
	}
	fmt.Fprintf(&b, "## %s\n\n", title)
	fmt.Fprintf(&b, "%d cases, %d scored, %d fields, %d errors (%d refusals), %d extra items.\n\n",
		s.Cases, s.Scored, s.Fields, s.Errors, s.Refusals, s.ExtraItems)
	b.WriteString("| Measure | Result | Target |\n|---|---|---|\n")
	row := func(name string, v, target float64) {
		mark := "pass"
		if v < target {
			mark = "below"
		}
		fmt.Fprintf(&b, "| %s | %.1f%% | %.0f%% (%s) |\n", name, v*100, target*100, mark)
	}
	row("Amount", s.AmountAcc, targetAmount)
	row("Currency", s.CurrencyAcc, targetCurrency)
	if s.Mode == "llm" {
		row("Category", s.CategoryAcc, targetCategory)
		fmt.Fprintf(&b, "| Income or expense | %.1f%% | |\n", s.KindAcc*100)
	}
	if s.ModelCalls > 0 {
		fmt.Fprintf(&b, "\n%d model calls. Tokens: %d in, %d out (%.0f in and %.0f out per call). ",
			s.ModelCalls, s.TokensIn, s.TokensOut, s.AvgTokensIn, s.AvgTokensOut)
		fmt.Fprintf(&b, "Estimated cost $%.4f, about $%.3f per 1,000 entries at $%.2f / $%.2f per million tokens. ",
			s.CostUSD, s.CostPer1000USD, rep.Config.PriceIn, rep.Config.PriceOut)
		fmt.Fprintf(&b, "Latency p50 %d ms, p95 %d ms.\n", s.LatencyP50MS, s.LatencyP95MS)
	}
	var misses []caseResult
	for _, r := range rep.Results {
		if len(r.Problems) > 0 {
			misses = append(misses, r)
		}
	}
	if len(misses) > 0 {
		b.WriteString("\n| Case | Text | Problem |\n|---|---|---|\n")
		for _, r := range misses {
			fmt.Fprintf(&b, "| %s | %s | %s |\n", r.ID, cell(r.Text), cell(strings.Join(r.Problems, "; ")))
		}
	}
	b.WriteString("\n")
	return b.String()
}

func cell(s string) string { return strings.ReplaceAll(s, "|", "\\|") }

func loadCases(dir string) ([]evalCase, error) {
	files, err := filepath.Glob(filepath.Join(dir, "*.jsonl"))
	if err != nil || len(files) == 0 {
		return nil, fmt.Errorf("no cases in %s", dir)
	}
	var out []evalCase
	seen := map[string]bool{}
	for _, f := range files {
		cs, err := loadFile(f, seen)
		if err != nil {
			return nil, err
		}
		out = append(out, cs...)
	}
	return out, nil
}

func loadFile(name string, seen map[string]bool) ([]evalCase, error) {
	fh, err := os.Open(name)
	if err != nil {
		return nil, err
	}
	defer fh.Close() //nolint:errcheck // read-only
	var out []evalCase
	sc := bufio.NewScanner(fh)
	for n := 1; sc.Scan(); n++ {
		if len(sc.Bytes()) == 0 {
			continue
		}
		var c evalCase
		if err := json.Unmarshal(sc.Bytes(), &c); err != nil {
			return nil, fmt.Errorf("%s:%d: %w", name, n, err)
		}
		if c.ID == "" || seen[c.ID] || len(c.Expected) == 0 || !parse.Kind(c.Kind).Valid() {
			return nil, fmt.Errorf("%s:%d: case needs a new id, a valid kind and at least one expected item", name, n)
		}
		seen[c.ID] = true
		out = append(out, c)
	}
	return out, sc.Err()
}
