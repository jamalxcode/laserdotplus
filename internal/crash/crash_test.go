package crash

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestBugsAreCaughtRecordedAndLoopsComeBack(t *testing.T) {
	log := filepath.Join(t.TempDir(), "crash.log")
	SetLog(log)
	defer SetLog("")
	func() {
		defer Guard("a request")
		var m map[string]int
		m["x"] = 1 // panics: assignment to a nil map
	}()
	runs := 0
	Keep("the watcher", time.Millisecond, func() {
		runs++
		if runs < 3 {
			panic("boom")
		}
	})
	done := make(chan struct{})
	Go("a background task", func() { defer close(done); panic("background") })
	<-done
	// The background task is recorded after its fn returns: wait for it
	// (a busy PC with a virus scanner can take longer than a few ms).
	var text string
	for end := time.Now().Add(2 * time.Second); time.Now().Before(end); time.Sleep(10 * time.Millisecond) {
		b, _ := os.ReadFile(log)
		if text = string(b); strings.Contains(text, "a background task") {
			break
		}
	}
	for _, want := range []string{"a request", "the watcher", "a background task", "nil map"} {
		if !strings.Contains(text, want) {
			t.Errorf("log lacks %q:\n%s", want, text)
		}
	}
	if runs != 3 || Count() < 4 {
		t.Errorf("runs %d, caught %d", runs, Count())
	}
}

// Laserdot+ never writes a file's name outside its own disk.
func TestRedactRemovesPaths(t *testing.T) {
	got := Redact(`open /Volumes/plex media/Films/secret.mkv: permission denied; also ~/Movies/x.mov.`)
	if strings.Contains(got, "secret") || strings.Contains(got, "Movies") || strings.Contains(got, "plex") && strings.Contains(got, "Films") {
		t.Errorf("%q", got)
	}
	// Windows paths (drive letters, network shares) are files' names too.
	for _, in := range []string{`open C:\Users\sam\Pictures\secret.jpg: denied`, `read D:/Films/secret.mkv`, `at \\nas\share\secret.mov.`} {
		if got := Redact(in); strings.Contains(got, "secret") {
			t.Errorf("%q", got)
		}
	}
}
