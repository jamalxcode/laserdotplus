package core

import (
	"os"
	"path/filepath"
	"testing"
	"time"
)

// TestWindowsDrivesDiagnostic (LASERDOT_DRIVE_DIAG=1 only): the engine's own
// drive list with the default settings, as the app gets it. Logs the drive
// letter, file system and state only — never a label, size or file.
func TestWindowsDrivesDiagnostic(t *testing.T) {
	if os.Getenv("LASERDOT_DRIVE_DIAG") == "" {
		t.Skip("set LASERDOT_DRIVE_DIAG=1")
	}
	// Not t.TempDir: the engine is not closed (below), and Windows cannot
	// remove files still open.
	dir, err := os.MkdirTemp("", "drive-diag")
	if err != nil {
		t.Fatal(err)
	}
	ld, err := Open(filepath.Join(dir, "index.db"))
	if err != nil {
		t.Fatal(err)
	}
	// No Close: it would wait for an attach still running; the process ends.
	ld.SetVolumeConfig(DefaultVolumeConfig())
	show := func(when string) {
		start := time.Now()
		ds := ld.Drives()
		t.Logf("%s: %d drives (the list took %v)", when, len(ds), time.Since(start).Round(time.Millisecond))
		for _, d := range ds {
			t.Logf("  drive %s fs=%s read_only=%v state=%s detail=%q entries=%d on_drive=%v encrypted=%v complete=%v",
				d.Mount, d.FSType, d.ReadOnly, d.State.State, d.State.Detail, d.Entries, d.OnDrive, d.Encrypted, d.Complete)
		}
	}
	show("before attaching")
	// What the engine does every few seconds: attach the drives that have an
	// index. Meanwhile the app keeps asking for the drive list.
	done := make(chan struct{})
	go func() {
		start := time.Now()
		attached, gone := ld.SyncDrives()
		t.Logf("SyncDrives took %v: attached=%v gone=%v", time.Since(start).Round(time.Millisecond), attached, gone)
		close(done)
	}()
	tick := time.NewTicker(3 * time.Second)
	defer tick.Stop()
	deadline := time.After(150 * time.Second)
	for {
		select {
		case <-done:
			show("after attaching")
			return
		case <-tick.C:
			listed := make(chan int, 1)
			go func() { listed <- len(ld.Drives()) }()
			select {
			case n := <-listed:
				t.Logf("while attaching: the list answers (%d drives)", n)
			case <-time.After(3 * time.Second):
				t.Logf("while attaching: the list DOES NOT ANSWER within 3 s")
			}
		case <-deadline:
			t.Logf("SyncDrives still running after 150 s")
			return
		}
	}
}
