// Package billing receives RevenueCat webhooks. The server never verifies App
// Store receipts itself; RevenueCat does that and tells us the entitlement.
//
// REVIEW GATE 4: Pro entitlement code is read line by line before merge.
package billing

import (
	"crypto/subtle"
	"encoding/json"
	"io"
)

// Authorized checks the Authorization header RevenueCat sends. The expected
// value is the secret you type into the RevenueCat dashboard.
func Authorized(header, secret string) bool {
	if secret == "" {
		return false
	}
	return subtle.ConstantTimeCompare([]byte(header), []byte(secret)) == 1 ||
		subtle.ConstantTimeCompare([]byte(header), []byte("Bearer "+secret)) == 1
}

// Event is the subset of the RevenueCat webhook body we use.
// Full reference: RevenueCat docs, "Webhooks" -> "Event types and fields".
type Event struct {
	ID               string   `json:"id"`
	Type             string   `json:"type"` // INITIAL_PURCHASE, RENEWAL, CANCELLATION, EXPIRATION, ...
	AppUserID        string   `json:"app_user_id"`
	ProductID        string   `json:"product_id"`
	EntitlementIDs   []string `json:"entitlement_ids"`
	ExpirationAtMs   *int64   `json:"expiration_at_ms"`
	Environment      string   `json:"environment"` // SANDBOX or PRODUCTION
	EventTimestampMs int64    `json:"event_timestamp_ms"`
}

func DecodeEvent(r io.Reader) (Event, error) {
	var body struct {
		Event Event `json:"event"`
	}
	err := json.NewDecoder(r).Decode(&body)
	return body.Event, err
}
