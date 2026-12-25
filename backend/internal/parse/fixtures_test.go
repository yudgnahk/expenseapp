package parse

import (
	"encoding/json"
	"os"
	"path/filepath"
	"slices"
	"testing"
)

// The fixtures live in eval/fixtures and are shared with the Swift tests.
func loadFixture(t *testing.T, name string, v any) {
	t.Helper()
	b, err := os.ReadFile(filepath.Join("..", "..", "..", "eval", "fixtures", name))
	if err != nil {
		t.Fatalf("read fixture: %v", err)
	}
	if err := json.Unmarshal(b, v); err != nil {
		t.Fatalf("decode fixture: %v", err)
	}
}

func TestParseAmountFixtures(t *testing.T) {
	var cases []struct {
		Input    string `json:"input"`
		OK       bool   `json:"ok"`
		Currency string `json:"currency"`
		Minor    int64  `json:"minor"`
	}
	loadFixture(t, "amounts.json", &cases)
	for _, c := range cases {
		got, ok := ParseAmount(c.Input, "VND")
		if ok != c.OK {
			t.Errorf("%q: ok=%v, want %v (got %+v)", c.Input, ok, c.OK, got)
			continue
		}
		if ok && (got.Minor != c.Minor || got.Currency != c.Currency) {
			t.Errorf("%q: got %d %s, want %d %s", c.Input, got.Minor, got.Currency, c.Minor, c.Currency)
		}
	}
}

func TestParseQuickTextFixtures(t *testing.T) {
	var cases []struct {
		Input string `json:"input"`
		OK    bool   `json:"ok"`
		Items []struct {
			Description string `json:"description"`
			Currency    string `json:"currency"`
			Minor       int64  `json:"minor"`
		} `json:"items"`
	}
	loadFixture(t, "quick_text.json", &cases)
	for _, c := range cases {
		items, ok := ParseQuickText(c.Input, "VND")
		if ok != c.OK {
			t.Errorf("%q: ok=%v, want %v (items %+v)", c.Input, ok, c.OK, items)
			continue
		}
		if !ok {
			continue
		}
		if len(items) != len(c.Items) {
			t.Errorf("%q: %d items, want %d", c.Input, len(items), len(c.Items))
			continue
		}
		for i, want := range c.Items {
			got := items[i]
			if got.Description != want.Description || got.Amount.Minor != want.Minor || got.Amount.Currency != want.Currency {
				t.Errorf("%q item %d: got %+v, want %+v", c.Input, i, got, want)
			}
		}
	}
}

func TestParseSpokenTextFixtures(t *testing.T) {
	type item struct {
		Description string `json:"description"`
		Currency    string `json:"currency"`
		Minor       int64  `json:"minor"`
		DaysAgo     int    `json:"days_ago"`
	}
	var cases []struct {
		Input string `json:"input"`
		OK    bool   `json:"ok"`
		Items []item `json:"items"`
	}
	loadFixture(t, "spoken_text.json", &cases)
	for _, c := range cases {
		var got []item
		items, ok := ParseSpokenText(c.Input, "VND")
		for _, it := range items {
			got = append(got, item{it.Description, it.Amount.Currency, it.Amount.Minor, it.DaysAgo})
		}
		if ok != c.OK || (ok && !slices.Equal(got, c.Items)) {
			t.Errorf("%q: got %v %+v, want %v %+v", c.Input, ok, got, c.OK, c.Items)
		}
	}
}

func TestFindAmountsSkipsWordsStartingWithUnit(t *testing.T) {
	ms := FindAmounts("35 kem", "VND")
	if len(ms) != 1 || ms[0].Amount.Minor != 35 || ms[0].Explicit {
		t.Fatalf("got %+v", ms)
	}
}
