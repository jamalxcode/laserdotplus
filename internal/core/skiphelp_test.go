package core

import (
	"runtime"
	"testing"
)

// notOnWindows skips a test whose subject Windows does not have (yet).
func notOnWindows(t *testing.T, why string) {
	t.Helper()
	if runtime.GOOS == "windows" {
		t.Skip("Windows: " + why)
	}
}
