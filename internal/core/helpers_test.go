package core

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"
	"time"
)

// put writes a file (and its folders) and backdates it by age.
func put(t *testing.T, p string, data []byte, age time.Duration) {
	t.Helper()
	os.MkdirAll(filepath.Dir(p), 0o755)
	if err := os.WriteFile(p, data, 0o644); err != nil {
		t.Fatal(err)
	}
	past(t, p, age)
}

// lib is an indexed test folder.
type lib struct {
	root string
	ld   *Laserdot
}

// expect compares a list of names.
func expect(t *testing.T, got []string, want ...string) {
	t.Helper()
	if want == nil {
		want = []string{}
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got %q, want %q", got, want)
	}
}
