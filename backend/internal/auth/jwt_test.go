package auth

import (
	"errors"
	"strings"
	"testing"
	"time"
)

func TestIssueVerify(t *testing.T) {
	s := NewSigner([]byte("test-key-test-key-test-key-test-key"), 15*time.Minute)
	tok, err := s.Issue("user-1", "device-1")
	if err != nil {
		t.Fatal(err)
	}
	c, err := s.Verify(tok)
	if err != nil || c.Subject != "user-1" || c.DeviceID != "device-1" {
		t.Fatalf("claims=%+v err=%v", c, err)
	}
}

func TestVerifyRejectsTamperingAndExpiry(t *testing.T) {
	s := NewSigner([]byte("test-key-test-key-test-key-test-key"), time.Minute)
	tok, _ := s.Issue("user-1", "")

	other := NewSigner([]byte("another-key-another-key-another-key"), time.Minute)
	if _, err := other.Verify(tok); !errors.Is(err, ErrInvalidToken) {
		t.Errorf("wrong key: %v", err)
	}
	parts := strings.Split(tok, ".")
	if _, err := s.Verify(parts[0] + "." + parts[1] + "x." + parts[2]); !errors.Is(err, ErrInvalidToken) {
		t.Errorf("tampered payload: %v", err)
	}
	if _, err := s.Verify("garbage"); !errors.Is(err, ErrInvalidToken) {
		t.Errorf("garbage: %v", err)
	}
	s.now = func() time.Time { return time.Now().Add(2 * time.Minute) }
	if _, err := s.Verify(tok); !errors.Is(err, ErrExpiredToken) {
		t.Errorf("expired: %v", err)
	}
}
