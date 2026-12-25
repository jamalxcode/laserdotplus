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
	// The removable letters again, every way of asking, all at once, each
	// for up to 60 s: which questions answer, and how long they take.
	for i := 0; i < 26; i++ {
		root := string(rune('A'+i)) + `:\`
		r, _ := windows.UTF16PtrFromString(root)
		if mask&(1<<i) == 0 || windows.GetDriveType(r) != windows.DRIVE_REMOVABLE {
			continue
		}
		dev, _ := windows.UTF16PtrFromString(`\\.\` + root[:2])
		star, _ := windows.UTF16PtrFromString(root + "*")
		ways := map[string]func() error{
			"stat": func() error { _, err := os.Stat(root); return err },
			"GetVolumeInformation": func() error {
				var fs [windows.MAX_PATH + 1]uint16
				return windows.GetVolumeInformation(r, nil, 0, nil, nil, nil, &fs[0], uint32(len(fs)))
			},
			"GetDiskFreeSpaceEx": func() error { var a, b, c uint64; return windows.GetDiskFreeSpaceEx(r, &a, &b, &c) },
			"FindFirstFile": func() error {
				var d windows.Win32finddata
				h, err := windows.FindFirstFile(star, &d)
				if err == nil {
					windows.FindClose(h)
				}
				return err
			},
			"media-check": func() error {
				h, err := windows.CreateFile(dev, 0, windows.FILE_SHARE_READ|windows.FILE_SHARE_WRITE, nil, windows.OPEN_EXISTING, 0, 0)
				if err != nil {
					return err
				}
				defer windows.CloseHandle(h)
				var n uint32
				return windows.DeviceIoControl(h, 0x2D0800 /* IOCTL_STORAGE_CHECK_VERIFY2 */, nil, 0, nil, 0, &n, nil)
			},
		}
		type res struct {
			way string
			err error
			d   time.Duration
		}
		out := make(chan res, len(ways))
		for way, f := range ways {
			go func() { s := time.Now(); err := f(); out <- res{way, err, time.Since(s)} }()
		}
		deadline := time.After(60 * time.Second)
		got := map[string]bool{}
	wait:
		for range ways {
			select {
			case x := <-out:
				got[x.way] = true
				t.Logf("%s %s: err=%v after %v", root, x.way, x.err, x.d.Round(time.Millisecond))
			case <-deadline:
				break wait
			}
		}
		for way := range ways {
			if !got[way] {
				t.Logf("%s %s: NO ANSWER in 60 s", root, way)
			}
		}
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
