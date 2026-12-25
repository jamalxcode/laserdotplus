package scan

import (
	"os"
	"strings"

	"golang.org/x/sys/windows"
)

type driveID struct {
	name, guid string
	serial     uint64
}

// isDriveRoot: "D:\" (or "D:/", "D:").
func isDriveRoot(p string) bool {
	p = strings.TrimRight(p, `\/`)
	return len(p) == 2 && p[1] == ':' && (p[0]|0x20) >= 'a' && (p[0]|0x20) <= 'z'
}

func rootOf(p string) string { return strings.TrimRight(p, `\/`) + `\` }

// driveIdentity names a drive by its label ("Archive"; "D" when it has
// none) and identifies it by its volume serial number and GUID path.
func driveIdentity(mount string) (driveID, bool) {
	if !isDriveRoot(mount) {
		return driveID{}, false
	}
	root := rootOf(mount)
	r, err := windows.UTF16PtrFromString(root)
	if err != nil {
		return driveID{}, false
	}
	var label [windows.MAX_PATH + 1]uint16
	var serial uint32
	id := driveID{name: strings.ToUpper(root[:1])}
	if windows.GetVolumeInformation(r, &label[0], uint32(len(label)), &serial, nil, nil, nil, 0) == nil {
		if l := strings.TrimSpace(windows.UTF16ToString(label[:])); l != "" {
			id.name = l
		}
		id.serial = uint64(serial)
	}
	var guid [64]uint16
	if windows.GetVolumeNameForVolumeMountPoint(r, &guid[0], uint32(len(guid))) == nil {
		id.guid = windows.UTF16ToString(guid[:])
	}
	return id, true
}

// driveRoots lists the drive letters other than the system drive (that is
// "This PC", indexed as the computer's own disk) and network drives
// (shares, not disks plugged in).
func driveRoots() ([]string, bool) {
	mask, err := windows.GetLogicalDrives()
	if err != nil {
		return nil, true
	}
	sys := strings.ToUpper(strings.TrimSpace(os.Getenv("SystemDrive")))
	if sys == "" {
		sys = "C:"
	}
	var out []string
	for i := 0; i < 26; i++ {
		if mask&(1<<i) == 0 {
			continue
		}
		root := string(rune('A'+i)) + `:\`
		if root[:2] == sys {
			continue
		}
		r, _ := windows.UTF16PtrFromString(root)
		switch windows.GetDriveType(r) {
		case windows.DRIVE_FIXED, windows.DRIVE_REMOVABLE, windows.DRIVE_CDROM, windows.DRIVE_RAMDISK:
			out = append(out, root)
		}
	}
	return out, true
}
