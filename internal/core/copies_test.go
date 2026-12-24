package core

import (
	"os"
	"path/filepath"
	"testing"
)

// 0.1.48: a file with the same name and size elsewhere is a copy; one with
// the same name but another size is not.
func TestCopiesByNameAndSize(t *testing.T) {
	// macOS: /var is /private/var, and the index keeps the real path.
	dir, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	ld := mustOpen(t, filepath.Join(t.TempDir(), "index.db"))
	defer ld.Close()
	write := func(rel, body string) string {
		p := filepath.Join(dir, rel)
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, []byte(body), 0o644); err != nil {
			t.Fatal(err)
		}
		return p
	}
	a := write("A/beach.jpg", "same bytes")
	b := write("B/beach.jpg", "same bytes")
	c := write("C/beach.jpg", "other size here")
	lone := write("D/lone.txt", "x")
	if _, err := ld.Index(dir); err != nil {
		t.Fatal(err)
	}
	got, err := ld.Copies([]string{a, b, c, lone, filepath.Join(dir, "missing")})
	if err != nil {
		t.Fatal(err)
	}
	if got[a] != 1 || got[b] != 1 {
		t.Errorf("a and b are copies of each other: %v", got)
	}
	if _, ok := got[c]; ok {
		t.Errorf("another size is not a copy: %v", got)
	}
	if _, ok := got[lone]; ok {
		t.Errorf("a file alone has no copy: %v", got)
	}
}
