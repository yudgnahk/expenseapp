package parse

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"

	"github.com/anthropics/anthropic-sdk-go/v2"
	"github.com/anthropics/anthropic-sdk-go/v2/option"
)

// ClaudeProvider calls the Claude Messages API with structured output.
// The API key comes from ANTHROPIC_API_KEY (Secret Manager in production).
type ClaudeProvider struct {
	client anthropic.Client
	model  string
	effort anthropic.OutputConfigEffort
}

// NewClaudeProvider builds a provider. model is e.g. "claude-haiku-5-5";
// effort is "low" for extraction (see docs/decisions.md).
func NewClaudeProvider(model, effort string, opts ...option.RequestOption) *ClaudeProvider {
	return &ClaudeProvider{
		client: anthropic.NewClient(opts...),
		model:  model,
		effort: anthropic.OutputConfigEffort(effort),
	}
}

func (p *ClaudeProvider) Name() string { return "claude:" + p.model }

func (p *ClaudeProvider) Extract(ctx context.Context, req Request) ([]Suggestion, Usage, error) {
	var blocks []anthropic.ContentBlockParamUnion
	for _, img := range req.Images {
		blocks = append(blocks, anthropic.NewImageBlockBase64(img.MediaType, img.Base64))
	}
	blocks = append(blocks, anthropic.NewTextBlock(userPrompt(req)))

	resp, err := p.client.Messages.New(ctx, anthropic.MessageNewParams{
		Model:     anthropic.Model(p.model),
		MaxTokens: 8000,
		System:    []anthropic.TextBlockParam{{Text: systemPrompt}},
		Messages:  []anthropic.MessageParam{anthropic.NewUserMessage(blocks...)},
		OutputConfig: anthropic.OutputConfigParam{
			Effort: p.effort,
			Format: anthropic.JSONOutputFormatParam{Schema: outputSchema},
		},
	})
	if err != nil {
		return nil, Usage{Model: p.model}, fmt.Errorf("claude: %w", err)
	}
	usage := Usage{Model: p.model, TokensIn: resp.Usage.InputTokens, TokensOut: resp.Usage.OutputTokens}
	if resp.StopReason == anthropic.StopReasonRefusal {
		return nil, usage, ErrRefused
	}
	var text strings.Builder
	for _, block := range resp.Content {
		if b, ok := block.AsAny().(anthropic.TextBlock); ok {
			text.WriteString(b.Text)
		}
	}
	var out struct {
		Transactions []Suggestion `json:"transactions"`
	}
	if err := json.Unmarshal([]byte(text.String()), &out); err != nil {
		return nil, usage, fmt.Errorf("%w: %v", ErrBadOutput, err)
	}
	return out.Transactions, usage, nil
}

// systemPrompt stays byte-identical between requests so it can be cached.
// Anything that varies (date, categories) goes in the user turn.
const systemPrompt = `You extract personal expense and income transactions from short texts, speech transcripts, receipt OCR, bank notifications and payment screenshots. Most users are Vietnamese.

Rules:
- Return every transaction the input describes, in order. Return an empty list if there is none.
- amount is a plain decimal string in major units with "." as the decimal separator and no grouping, e.g. "35000" or "12.50".
- Vietnamese money words: "k", "nghìn", "ngàn" mean x1,000; "tr", "triệu", "củ" mean x1,000,000; "1tr2" means 1,200,000; "1.200.000đ" means 1200000 VND.
- currency is an ISO 4217 code. If the input names none, use the user's primary currency.
- occurred_at is RFC 3339 with the user's UTC offset. Resolve relative dates ("hôm qua", "tối thứ 6") from the current time given. Use "" if the input gives no hint, and the app will use the current time.
- category_key must be one of the keys listed. Use "" if none fits.
- merchant is the shop or service name if one is clear, otherwise "". note is a short description in the user's words.
- kind is "expense" unless the input clearly describes income or a transfer between the user's own accounts.
- Never invent a value. If a field is unclear, give your best reading and a low confidence for it.`

func userPrompt(req Request) string {
	var b strings.Builder
	tz := "UTC"
	if req.TimeZone != nil {
		tz = req.TimeZone.String()
	}
	now := req.Now
	if req.TimeZone != nil {
		now = now.In(req.TimeZone)
	}
	fmt.Fprintf(&b, "Input kind: %s\nCurrent time: %s (%s)\nLocale: %s\nPrimary currency: %s\nCategory keys:\n",
		req.Kind, now.Format("2006-01-02T15:04:05Z07:00 Monday"), tz, req.Locale, req.PrimaryCurrency)
	for _, c := range req.Categories {
		fmt.Fprintf(&b, "- %s (%s)\n", c.Key, c.Name)
	}
	if len(req.Images) > 0 {
		fmt.Fprintf(&b, "\n%d image(s) attached above.\n", len(req.Images))
	}
	if req.Text != "" {
		fmt.Fprintf(&b, "\nInput:\n<input>\n%s\n</input>\n", req.Text)
	}
	return b.String()
}

var outputSchema = map[string]any{
	"type":                 "object",
	"additionalProperties": false,
	"required":             []string{"transactions"},
	"properties": map[string]any{
		"transactions": map[string]any{
			"type": "array",
			"items": map[string]any{
				"type":                 "object",
				"additionalProperties": false,
				"required":             []string{"kind", "amount", "currency", "occurred_at", "merchant", "note", "category_key", "confidence"},
				"properties": map[string]any{
					"kind":         map[string]any{"type": "string", "enum": []string{"expense", "income", "transfer"}},
					"amount":       map[string]any{"type": "string"},
					"currency":     map[string]any{"type": "string"},
					"occurred_at":  map[string]any{"type": "string"},
					"merchant":     map[string]any{"type": "string"},
					"note":         map[string]any{"type": "string"},
					"category_key": map[string]any{"type": "string"},
					"confidence": map[string]any{
						"type":                 "object",
						"additionalProperties": false,
						"required":             []string{"amount", "currency", "category", "occurred_at"},
						"properties": map[string]any{
							"amount":      map[string]any{"type": "number"},
							"currency":    map[string]any{"type": "number"},
							"category":    map[string]any{"type": "number"},
							"occurred_at": map[string]any{"type": "number"},
						},
					},
				},
			},
		},
	},
}
