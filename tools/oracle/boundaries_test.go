package main

import "testing"

func TestRejectMutatedSnapshot(t *testing.T) {
	f := boundary{ID: "mutation", Rules: []string{"set(log.body, 1 / 0)"}, Stage: "editor", Rule: 1}
	if err := verifyBoundary(f); err != nil {
		t.Fatal(err)
	}
	f.Rule = 2
	if verifyBoundary(f) == nil {
		t.Fatal("ignored wrong rule")
	}
	f.Rule = 1
	f.Stage = "condition"
	if verifyBoundary(f) == nil {
		t.Fatal("ignored wrong stage")
	}
}
