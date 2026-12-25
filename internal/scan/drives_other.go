//go:build !windows

package scan

type driveID struct {
	name, guid string
	serial     uint64
}

// driveIdentity: Windows only (drive letters).
func driveIdentity(string) (driveID, bool) { return driveID{}, false }

// driveRoots: Windows only; elsewhere drives are folders in /Volumes or /media.
func driveRoots() ([]string, bool) { return nil, false }
