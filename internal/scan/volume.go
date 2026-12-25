package scan

import (
	"errors"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"
)

// IsNetworkVolume reports whether path is on a network file system (SMB,
// NFS, AFP, WebDAV; on Linux also CIFS/SMB2, 9p and network FUSE mounts such
// as sshfs), where change events are unreliable and polling is used instead
// (spec §2.6.6). False when it cannot tell.
func IsNetworkVolume(path string) bool {
	st, err := statFS(path)
	return err == nil && networkFS[st.fsType]
}

// Volume describes a mounted volume (spec §9, §17.3).
type Volume struct {
	Mount string
	// Name is the display name: the mount folder's name, e.g. "Archive".
	Name string
	// FSType: apfs, hfs, exfat, msdos, ntfs, ext4…
	FSType     string
	ReadOnly   bool
	TotalBytes uint64
	FreeBytes  uint64
	// Dev is the device number of the mount point.
	Dev uint64
	// UUID: the volume's own identifier (macOS; "" when it has none).
	UUID string
	// StableInodes: inode numbers survive remounts. FAT and exFAT synthesize
	// them per mount, so they cannot identify files across mounts.
	StableInodes bool
	// Hidden: not a drive a person would recognize, so not offered: macOS
	// mounts it "don't browse" (an update or developer disk image, a Time
	// Machine snapshot — Finder hides those too), its folder name starts
	// with a dot, or it is the startup disk's Recovery volume.
	Hidden bool
}

// VolumeAt returns facts about the volume mounted at (or containing) mount.
func VolumeAt(mount string) (Volume, error) {
	info, err := os.Stat(mount)
	if err != nil {
		return Volume{}, err
	}
	st, err := statFS(mount)
	if err != nil {
		return Volume{}, err
	}
	name := filepath.Base(mount)
	if name == "/" || name == "." || name == "" {
		name = "/"
	}
	stable := true
	switch st.fsType {
	case "msdos", "exfat", "vfat", "fat", "fat32":
		stable = false
	}
	dev, uuid := devOf(info), mountUUID(mount, info)
	// Windows: a drive is a letter (D:\), named by its label, told apart
	// by its volume serial number and GUID.
	if id, ok := driveIdentity(mount); ok {
		name, dev, uuid = id.name, id.serial, id.guid
	}
	return Volume{
		Mount:        mount,
		Name:         name,
		FSType:       st.fsType,
		ReadOnly:     st.readOnly,
		TotalBytes:   st.total,
		FreeBytes:    st.free,
		Dev:          dev,
		UUID:         uuid,
		StableInodes: stable,
		Hidden:       st.hidden || strings.HasPrefix(name, ".") || systemVolume(name, st.device),
	}, nil
}

// mountUUID is the UUID of the volume mounted at mount — only if a volume is
// mounted there: a plain folder would get the UUID of the disk it is on,
// shared by every folder on that disk.
func mountUUID(mount string, info os.FileInfo) string {
	parent, err := os.Stat(filepath.Dir(mount))
	if err != nil || filepath.Dir(mount) == mount || devOf(parent) == devOf(info) {
		return ""
	}
	return volumeUUID(mount)
}

// systemVolume: a volume of the startup disk's own container that macOS
// mounts in /Volumes (Recovery), not a drive.
func systemVolume(name, device string) bool {
	if device == "" || name != "Recovery" {
		return false
	}
	root, err := statFS("/")
	return err == nil && sameContainer(root.device, device)
}

// sameContainer: /dev/disk3s1s1 and /dev/disk3s3 are on disk3.
func sameContainer(a, b string) bool {
	disk := func(d string) string {
		n := strings.TrimPrefix(d, "/dev/disk") // "3s1s1"
		if i := strings.IndexByte(n, 's'); i >= 0 {
			n = n[:i]
		}
		return n
	}
	return strings.HasPrefix(a, "/dev/disk") && disk(a) == disk(b)
}

// ListVolumes lists the volumes mounted in dir (/Volumes on macOS; "" on
// Windows: the drive letters), sorted
// by mount path. With mountsOnly, a folder counts only if it is a mount
// point (its device differs from dir's); tests pass false to use plain
// folders as stand-in drives. Symlinks (/Volumes/Macintosh HD → /) are
// skipped.
func ListVolumes(dir string, mountsOnly bool) []Volume {
	// The self-test on the owner's Mac (the CI runner) lists only its own
	// test drive: the drives plugged into that Mac, their names and files,
	// must never reach a report, a screenshot or an index the test makes.
	only := map[string]bool{}
	for _, m := range strings.Split(os.Getenv("LASERDOT_ONLY_VOLUMES"), ",") {
		if m = strings.TrimSpace(m); m != "" {
			only[filepath.Clean(m)] = true
		}
	}
	if dir == "" {
		if roots, ok := driveRoots(); ok { // Windows: the drive letters
			var asked []string
			for _, r := range roots {
				if len(only) == 0 || only[filepath.Clean(r)] {
					asked = append(asked, r)
				}
			}
			// All at once, each for at most DriveWait: a drive that does not
			// answer (a card reader's slot, a disk spinning up) is left out
			// this time instead of holding up every other drive.
			found := make([]*Volume, len(asked))
			var wg sync.WaitGroup
			for i, r := range asked {
				wg.Add(1)
				go func() {
					defer wg.Done()
					if v, err := volumeAtWithin(r, DriveWait); err == nil {
						found[i] = &v
					}
				}()
			}
			wg.Wait()
			var out []Volume
			for _, v := range found {
				if v != nil {
					out = append(out, *v)
				}
			}
			return out
		}
	}
	parent, err := os.Stat(dir)
	if err != nil {
		return nil
	}
	des, err := os.ReadDir(dir)
	if err != nil {
		return nil
	}
	var out []Volume
	for _, de := range des {
		path := filepath.Join(dir, de.Name())
		if len(only) > 0 && !only[path] {
			continue
		}
		m, err := os.Lstat(path)
		if err != nil || !m.IsDir() || (mountsOnly && devOf(m) == devOf(parent)) {
			continue
		}
		if path, err = filepath.EvalSymlinks(path); err != nil {
			continue
		}
		if abs, err := filepath.Abs(path); err == nil {
			path = abs
		}
		if v, err := VolumeAt(path); err == nil {
			out = append(out, v)
		}
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Mount < out[j].Mount })
	return out
}

// DriveWait: how long ListVolumes waits for one Windows drive letter.
var DriveWait = 2 * time.Second

// probes: the drive letters being asked about now. A letter that hangs keeps
// its one question going in the background; later lists wait on the same
// answer instead of asking again, so a stuck drive costs one goroutine.
var (
	probesMu sync.Mutex
	probes   = map[string]*probe{}
	lastGood = map[string]Volume{} // each letter's last answer: a slow drive keeps it
)

type probe struct {
	since time.Time     // when the question was asked
	done  chan struct{} // closed when v and err are set
	v     Volume
	err   error
}

// volumeAt is VolumeAt (tests stand in a drive that hangs).
var volumeAt = VolumeAt

// VolumeAtWithin is VolumeAt for at most DriveWait (a drive that hangs is
// answered from its last answer, or not at all).
func VolumeAtWithin(mount string) (Volume, error) { return volumeAtWithin(mount, DriveWait) }

// errDriveNotAnswering: the drive did not answer within the wait.
var errDriveNotAnswering = errors.New("the drive is not answering")

func volumeAtWithin(root string, wait time.Duration) (Volume, error) {
	probesMu.Lock()
	p, ok := probes[root]
	if !ok {
		p = &probe{since: time.Now(), done: make(chan struct{})}
		probes[root] = p
		go func() {
			p.v, p.err = volumeAt(root)
			probesMu.Lock()
			delete(probes, root)
			if p.err == nil {
				lastGood[root] = p.v
			} else {
				delete(lastGood, root)
			}
			probesMu.Unlock()
			close(p.done)
		}()
	}
	stuck := ok && time.Since(p.since) >= wait
	probesMu.Unlock()
	if stuck {
		// Already known not to answer: no second wait (every index and
		// every drive list would pay it again).
		wait = 0
	}
	t := time.NewTimer(wait)
	defer t.Stop()
	select {
	case <-p.done:
		return p.v, p.err
	case <-t.C:
		// Slow, not gone (a disk spinning up): as it was last time, so an
		// attached drive is not taken for unplugged.
		probesMu.Lock()
		v, ok := lastGood[root]
		probesMu.Unlock()
		if ok {
			return v, nil
		}
		return Volume{}, errDriveNotAnswering
	}
}

// NotAnswering lists the drive letters asked about for longer than DriveWait
// without an answer, and with no earlier answer to stand in: a drive that is
// there but stuck (a card reader that hangs), shown so instead of missing.
func NotAnswering() []string {
	probesMu.Lock()
	defer probesMu.Unlock()
	var out []string
	for root, p := range probes {
		if _, ok := lastGood[root]; !ok && time.Since(p.since) >= DriveWait {
			out = append(out, root)
		}
	}
	sort.Strings(out)
	return out
}

// FreeBytes is the space free for this user on the volume holding path.
func FreeBytes(path string) (uint64, error) {
	st, err := statFS(path)
	return st.free, err
}
