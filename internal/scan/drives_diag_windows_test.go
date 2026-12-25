package scan

import (
	"os"
	"testing"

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
		if _, err := os.Stat(root); err != nil {
			line += " stat-error=" + err.Error()
		}
		if st, err := statFS(root); err != nil {
			line += " statfs-error=" + err.Error()
		} else {
			line += " fs=" + st.fsType
			if st.readOnly {
				line += " read-only"
			}
		}
		if v, err := VolumeAt(root); err != nil {
			line += " volume-error=" + err.Error()
		} else if v.Hidden {
			line += " hidden"
		}
		t.Log(line)
	}
	roots, ok := driveRoots()
	t.Logf("driveRoots=%v ok=%v", roots, ok)
	for _, v := range ListVolumes("", true) {
		t.Logf("listed %s fs=%s hidden=%v", v.Mount, v.FSType, v.Hidden)
	}
}
