.PHONY: run test lint eval eval-llm token docker

run:          ## start the API on :8080 (fake LLM unless ANTHROPIC_API_KEY is set)
	go run ./cmd/server

test:
	go test -race ./...

lint:
	gofmt -l . | (! grep .) || (echo "gofmt needed"; exit 1)
	go vet ./...
	go run honnef.co/go/tools/cmd/staticcheck@latest ./...

eval:         ## offline rule-parser eval, free
	go run ./cmd/eval -mode rules -min-amount-acc 1

eval-llm:     ## real model eval, costs money, needs ANTHROPIC_API_KEY or `ant auth login`
	go run ./cmd/eval -mode llm -out eval-report.json

token:        ## print a dev access token
	@go run ./cmd/devtoken

docker:
	docker build -t expenseapp-api .
