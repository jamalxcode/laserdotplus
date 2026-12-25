package scan

import (
	"path/filepath"
	"strings"

	"golang.org/x/sys/windows"
)

type fsInfo struct {
	fsType      string
	readOnly    bool
	total, free uint64
	hidden      bool   // macOS only
	device      string // macOS only
}

func statFS(path string) (fsInfo, error) {
	abs, err := filepath.Abs(path)
	if err != nil {
		return fsInfo{}, err
	}
	p, err := windows.UTF16PtrFromString(abs)
	if err != nil {
		return fsInfo{}, err
	}
	var root [windows.MAX_PATH + 1]uint16
	if err := windows.GetVolumePathName(p, &root[0], uint32(len(root))); err != nil {
		return fsInfo{}, err
	}
	var st fsInfo
	var avail, total, free uint64
	if err := windows.GetDiskFreeSpaceEx(&root[0], &avail, &total, &free); err != nil {
		return fsInfo{}, err
	}
	st.total, st.free = total, avail
	var fsName [windows.MAX_PATH + 1]uint16
	var flags uint32
	if windows.GetVolumeInformation(&root[0], nil, 0, nil, nil, &flags, &fsName[0], uint32(len(fsName))) == nil {
		st.fsType = strings.ToLower(windows.UTF16ToString(fsName[:])) // ntfs, exfat, fat32, refs
		st.readOnly = flags&windows.FILE_READ_ONLY_VOLUME != 0
	}
	if windows.GetDriveType(&root[0]) == windows.DRIVE_REMOTE {
		st.fsType = "smb"
	}
	if st.fsType == "" {
		st.fsType = "unknown"
	}
	return st, nil
}

var networkFS = map[string]bool{"smb": true}
