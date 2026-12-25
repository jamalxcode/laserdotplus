package scan

import (
	"os"
	"testing"
	"time"

	"golang.org/x/sys/windows"
)

// TestWindowsDriveDiagnostic (LASERDOT_DRIVE_DIAG=1 only): what Windows says
// about each drive letter and what ListVolumes makes of it. It logs only the
// letter, the drive type, the file system and whether it could be read — never
// a drive's label, size or files (they must not reach a CI log).
func TestWindowsDriveDiagnostic(t *testing.T) {
	if os.Getenv("LASERDOT_DRIVE_DIAG") == "" {
		t.Skip("set LASERDOT_DRIVE_DIAG=1")
	}
	types := map[uint32]string{0: "unknown", 1: "no-root", 2: "removable", 3: "fixed", 4: "remote", 5: "cdrom", 6: "ramdisk"}
	mask, err := windows.GetLogicalDrives()
	t.Logf("GetLogicalDrives mask=%b err=%v SystemDrive=%q", mask, err, os.Getenv("SystemDrive"))
	for i := 0; i < 26; i++ {
		if mask&(1<<i) == 0 {
			continue
		}
		root := string(rune('A'+i)) + `:\`
		r, _ := windows.UTF16PtrFromString(root)
		line := root + " type=" + types[windows.GetDriveType(r)]
		// Each question for at most 5 s: a drive that hangs is named.
		ask := func(what string, f func() string) bool {
			done := make(chan string, 1)
			go func() { done <- f() }()
			select {
			case s := <-done:
				line += s
				return true
			case <-time.After(5 * time.Second):
				line += " HANGS-at-" + what
				return false
			}
		}
		_ = ask("stat", func() string {
			if _, err := os.Stat(root); err != nil {
				return " stat-error=" + err.Error()
			}
			return " stat-ok"
		}) && ask("statfs", func() string {
			st, err := statFS(root)
			if err != nil {
				return " statfs-error=" + err.Error()
			}
			if st.readOnly {
				return " fs=" + st.fsType + " read-only"
			}
			return " fs=" + st.fsType
		})
		t.Log(line)
	}
	roots, ok := driveRoots()
	t.Logf("driveRoots=%v ok=%v", roots, ok)
	start := time.Now()
	vols := ListVolumes("", true)
	t.Logf("ListVolumes took %v", time.Since(start).Round(time.Millisecond))
	for _, v := range vols {
		t.Logf("listed %s fs=%s hidden=%v", v.Mount, v.FSType, v.Hidden)
	}
}
