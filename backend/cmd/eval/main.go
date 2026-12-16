// Command eval scores the parse pipeline against eval/cases/*.jsonl.
//
//	go run ./cmd/eval -mode rules   # offline, free; runs in CI on every push
//	go run ./cmd/eval -mode llm     # calls the real model; needs ANTHROPIC_API_KEY, costs money
//
// In rules mode only cases the rule parser is confident about are scored, and
// they must all be right: rules may say "not sure", but never be wrong.
//
// In llm mode every case goes to the model by default (-path provider), so the
// numbers describe the model alone. -path service runs rules first, as the
// server does, and reports which path answered each case.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"os"
	"time"

	"expenseapp/backend/internal/categories"
	"expenseapp/backend/internal/parse"
)

func main() {
	dir := flag.String("cases", "../eval/cases", "directory of *.jsonl cases")
	mode := flag.String("mode", "rules", "rules or llm")
	model := flag.String("model", "claude-haiku-5-5", "model for -mode llm")
	effort := flag.String("effort", "low", "effort for -mode llm: low, medium or high")
	path := flag.String("path", "provider", "llm mode: provider (every case to the model) or service (rules first)")
	priceIn := flag.Float64("price-in", 0.10, "USD per million input tokens, for the cost estimate")
	priceOut := flag.Float64("price-out", 0.50, "USD per million output tokens, for the cost estimate")
	outFile := flag.String("out", "", "write the full JSON report, with every case, to this file")
	mdFile := flag.String("md", "", "append a Markdown summary to this file (for example $GITHUB_STEP_SUMMARY)")
	minAmount := flag.Float64("min-amount-acc", 0, "exit 1 if amount accuracy is below this (0 to 1)")
	flag.Parse()

	cases, err := loadCases(*dir)
	if err != nil {
		fail(err)
	}
	var cats []parse.CategoryOption
	for _, c := range categories.Defaults("vi") {
		cats = append(cats, parse.CategoryOption{Key: c.SystemKey, Name: c.Name})
	}
	tz, err := time.LoadLocation("Asia/Ho_Chi_Minh")
	if err != nil {
		fail(err)
	}

	cfg := config{Mode: *mode, PriceIn: *priceIn, PriceOut: *priceOut}
	var parser parseFunc
	switch *mode {
	case "rules":
		parser = rulesParser
	case "llm":
		cfg.Model, cfg.Effort, cfg.Path = *model, *effort, *path
		parser, err = llmParser(parse.NewClaudeProvider(*model, *effort), *path, tz, cats)
		if err != nil {
			fail(err)
		}
	default:
		fail(fmt.Errorf("unknown -mode %q", *mode))
	}

	rep := run(context.Background(), cfg, cases, parser)
	for _, r := range rep.Results {
		for _, p := range r.Problems {
			fmt.Printf("%s: %s\n", r.ID, p)
		}
	}
	sum, _ := json.MarshalIndent(rep.Summary, "", "  ")
	fmt.Println(string(sum))

	if *outFile != "" {
		b, _ := json.MarshalIndent(rep, "", "  ")
		if err := os.WriteFile(*outFile, append(b, '\n'), 0o644); err != nil {
			fail(err)
		}
	}
	if *mdFile != "" {
		f, err := os.OpenFile(*mdFile, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644)
		if err != nil {
			fail(err)
		}
		_, werr := f.WriteString(markdown(rep))
		if err := errors.Join(werr, f.Close()); err != nil {
			fail(err)
		}
	}
	if rep.Summary.AmountAcc < *minAmount {
		fmt.Fprintf(os.Stderr, "amount accuracy %.3f is below %.3f\n", rep.Summary.AmountAcc, *minAmount)
		os.Exit(1)
	}
}

func fail(err error) {
	fmt.Fprintln(os.Stderr, err)
	os.Exit(1)
}
