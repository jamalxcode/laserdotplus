package core

import (
	"os"
	"runtime"
	"testing"
	"time"
)

// notOnWindows skips a test whose subject Windows does not have (yet).
func notOnWindows(t *testing.T, why string) {
	t.Helper()
	if runtime.GOOS == "windows" {
		t.Skip("Windows: " + why)
	}
}

// patientTempDir is t.TempDir, but its removal is retried for a few seconds:
// on Windows a virus scanner can hold a file just written (an index) open
// for a moment, and a file that is open cannot be deleted there.
func patientTempDir(t *testing.T) string {
	t.Helper()
	dir, err := os.MkdirTemp("", "ldtest")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		var err error
		for end := time.Now().Add(20 * time.Second); time.Now().Before(end); time.Sleep(200 * time.Millisecond) {
			if err = os.RemoveAll(dir); err == nil {
				return
			}
		}
		// On Windows a virus scanner can hold a new database for a while; a
		// temp folder left behind says nothing about what was tested.
		if runtime.GOOS == "windows" {
			t.Logf("left behind: %v", err)
			return
		}
		t.Error(err)
	})
	return dir
}
