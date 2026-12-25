package core

import (
	"os"
	"path/filepath"
	"testing"
)

// TestWindowsDrivesDiagnostic (LASERDOT_DRIVE_DIAG=1 only): the engine's own
// drive list with the default settings, as the app gets it. Logs the drive
// letter, file system and state only — never a label, size or file.
func TestWindowsDrivesDiagnostic(t *testing.T) {
	if os.Getenv("LASERDOT_DRIVE_DIAG") == "" {
		t.Skip("set LASERDOT_DRIVE_DIAG=1")
	}
	ld, err := Open(filepath.Join(t.TempDir(), "index.db"))
	if err != nil {
		t.Fatal(err)
	}
	defer ld.Close()
	ld.SetVolumeConfig(DefaultVolumeConfig())
	ds := ld.Drives()
	t.Logf("%d drives", len(ds))
	for _, d := range ds {
		t.Logf("drive %s fs=%s read_only=%v state=%s detail=%q", d.Mount, d.FSType, d.ReadOnly, d.State.State, d.State.Detail)
	}
}
