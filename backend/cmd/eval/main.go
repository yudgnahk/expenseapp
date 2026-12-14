// Command eval scores the parse pipeline against eval/cases/*.jsonl.
//
//	go run ./cmd/eval -mode rules   # offline, free; runs in CI on every push
//	go run ./cmd/eval -mode llm     # calls the real provider; needs ANTHROPIC_API_KEY, costs money
//
// In rules mode only cases the rule parser is confident about are scored, and
// they must all be right: rules may say "not sure", but never be wrong.
package main

import (
	"bufio"
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"time"

	"expenseapp/backend/internal/categories"
	"expenseapp/backend/internal/parse"
)

type expected struct {
	AmountMinor int64  `json:"amount_minor"`
	Currency    string `json:"currency"`
	CategoryKey string `json:"category_key"`
}

type evalCase struct {
	ID       string     `json:"id"`
	Kind     string     `json:"kind"`
	Text     string     `json:"text"`
	Expected []expected `json:"expected"`
}

type summary struct {
	Mode        string  `json:"mode"`
	Cases       int     `json:"cases"`
	Scored      int     `json:"scored"`
	Errors      int     `json:"errors"`
	AmountAcc   float64 `json:"amount_accuracy"`
	CurrencyAcc float64 `json:"currency_accuracy"`
	CategoryAcc float64 `json:"category_accuracy"`
	TokensIn    int64   `json:"tokens_in"`
	TokensOut   int64   `json:"tokens_out"`
}

func main() {
	dir := flag.String("cases", "../eval/cases", "directory of *.jsonl cases")
	mode := flag.String("mode", "rules", "rules or llm")
	model := flag.String("model", "claude-haiku-5-5", "model for -mode llm")
	minAmount := flag.Float64("min-amount-acc", 0, "exit 1 if amount accuracy is below this (0 to 1)")
	flag.Parse()

	cases, err := loadCases(*dir)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	var cats []parse.CategoryOption
	for _, c := range categories.Defaults("vi") {
		cats = append(cats, parse.CategoryOption{Key: c.SystemKey, Name: c.Name})
	}
	tz, _ := time.LoadLocation("Asia/Ho_Chi_Minh")
	svc := &parse.Service{}
	if *mode == "llm" {
		svc.Provider = parse.NewClaudeProvider(*model, "low")
	}

	s := summary{Mode: *mode, Cases: len(cases)}
	var amountOK, currencyOK, categoryOK, fields int
	for _, c := range cases {
		var got []parse.Transaction
		if *mode == "rules" {
			items, ok := parse.ParseQuickText(c.Text, "VND")
			if !ok {
				continue // rules said "not sure": fine
			}
			for _, it := range items {
				got = append(got, parse.Transaction{AmountMinor: it.Amount.Minor, Currency: it.Amount.Currency})
			}
		} else {
			res, err := svc.Parse(context.Background(), parse.Request{
				Kind: parse.Kind(c.Kind), Text: c.Text, Locale: "vi-VN", TimeZone: tz,
				PrimaryCurrency: "VND", Categories: cats,
			})
			if res.Usage != nil {
				s.TokensIn += res.Usage.TokensIn
				s.TokensOut += res.Usage.TokensOut
			}
			if err != nil {
				s.Errors++
				fmt.Fprintf(os.Stderr, "%s: %v\n", c.ID, err)
				continue
			}
			got = res.Transactions
		}
		s.Scored++
		for i, want := range c.Expected {
			fields++
			if i >= len(got) {
				fmt.Printf("MISS %s #%d: no transaction\n", c.ID, i)
				continue
			}
			g := got[i]
			if g.AmountMinor == want.AmountMinor {
				amountOK++
			} else {
				fmt.Printf("AMOUNT %s #%d: got %d, want %d\n", c.ID, i, g.AmountMinor, want.AmountMinor)
			}
			if g.Currency == want.Currency {
				currencyOK++
			}
			if *mode == "rules" || g.CategoryKey == want.CategoryKey {
				categoryOK++ // rules do not pick categories
			}
		}
	}
	if fields > 0 {
		s.AmountAcc = float64(amountOK) / float64(fields)
		s.CurrencyAcc = float64(currencyOK) / float64(fields)
		s.CategoryAcc = float64(categoryOK) / float64(fields)
	}
	out, _ := json.MarshalIndent(s, "", "  ")
	fmt.Println(string(out))
	if s.AmountAcc < *minAmount {
		fmt.Fprintf(os.Stderr, "amount accuracy %.3f is below %.3f\n", s.AmountAcc, *minAmount)
		os.Exit(1)
	}
}

func loadCases(dir string) ([]evalCase, error) {
	files, err := filepath.Glob(filepath.Join(dir, "*.jsonl"))
	if err != nil || len(files) == 0 {
		return nil, fmt.Errorf("no cases in %s", dir)
	}
	var out []evalCase
	for _, f := range files {
		fh, err := os.Open(f)
		if err != nil {
			return nil, err
		}
		sc := bufio.NewScanner(fh)
		for n := 1; sc.Scan(); n++ {
			if len(sc.Bytes()) == 0 {
				continue
			}
			var c evalCase
			if err := json.Unmarshal(sc.Bytes(), &c); err != nil {
				fh.Close()
				return nil, fmt.Errorf("%s:%d: %w", f, n, err)
			}
			out = append(out, c)
		}
		fh.Close()
	}
	return out, nil
}
