package core

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// A folder named like a system file (.DS_Store) may hold anything: the folder
// around it is not empty.
func TestAFolderNamedLikeASystemFileIsNotEmpty(t *testing.T) {
	root := t.TempDir()
	keep := filepath.Join(root, "Album")
	if err := os.MkdirAll(filepath.Join(keep, ".DS_Store"), 0o755); err != nil {
		t.Fatal(err)
	}
	os.WriteFile(filepath.Join(keep, ".DS_Store", "wedding.jpg"), []byte("photo"), 0o644)
	if EmptyOnDisk(keep) {
		t.Errorf("a folder holding a folder named .DS_Store counts as empty")
	}
	for _, j := range findJunk(root, nil, nil) {
		if strings.HasPrefix(j.Path, keep) {
			t.Errorf("offered %s (%s)", j.Path, j.Why)
		}
	}
}

// A drive's records are written only to that drive: a list kept for one drive
// is not written to another drive now attached at the same place.
func TestOpenedDatesAreWrittenOnlyToTheirOwnDrive(t *testing.T) {
	m := newMac(t)
	card := makeDrive(t, m.vols, "Card")
	if _, err := m.ld.CreateDriveIndex(card, DriveOptions{}); err != nil {
		t.Fatal(err)
	}
	list := filepath.Join(card, ".laserdot", openedListFile)
	var id string
	for _, d := range m.ld.drives {
		if d.mount == card {
			id = d.identity()
		}
	}
	o := &m.ld.od
	o.mu.Lock()
	o.load(openedListKey(list, "another-drive"))["film.mkv"] = 42
	o.dirty[openedListKey(list, "another-drive")] = true
	o.mu.Unlock()
	m.ld.saveOpened()
	if b, _ := os.ReadFile(list); strings.Contains(string(b), "film.mkv") {
		t.Fatalf("another drive's dates were written to this one: %q", b)
	}
	o.mu.Lock()
	o.load(openedListKey(list, id))["clip.mov"] = 7
	o.dirty[openedListKey(list, id)] = true
	o.mu.Unlock()
	m.ld.saveOpened()
	if b, _ := os.ReadFile(list); !strings.Contains(string(b), "clip.mov") {
		t.Errorf("the drive's own dates were not written: %q", b)
	}
}

// A date read for a file on a drive that has left since is kept nowhere —
// never in this Mac's list.
func TestOpenedDateOfAGoneDriveIsNotKeptOnThisMac(t *testing.T) {
	m := newMac(t)
	if _, _, ok := m.ld.openedKey(nil, filepath.Join(m.vols, "Gone", "film.mkv")); ok {
		t.Errorf("a gone drive's file was filed")
	}
	m.ld.rememberOpened(nil, []string{filepath.Join(m.vols, "Gone", "film.mkv")}, map[int]int64{0: 5})
	if b, _ := os.ReadFile(filepath.Join(m.base, "data", openedListFile)); strings.Contains(string(b), "Gone") {
		t.Errorf("this Mac's list names a drive's file: %q", b)
	}
}

// A list that could not be written is written the next time.
func TestUnsavedOpenedDatesAreWrittenNextTime(t *testing.T) {
	m := newMac(t)
	list := filepath.Join(m.base, "data", openedListFile)
	os.MkdirAll(list+".tmp", 0o755) // the write fails while this is in the way
	p := filepath.Join(m.base, "home", "a.txt")
	m.ld.rememberOpened(nil, []string{p}, map[int]int64{0: 9})
	if _, err := os.Stat(list); err == nil {
		t.Fatalf("written despite the failure")
	}
	os.Remove(list + ".tmp")
	m.ld.saveOpened()
	if b, _ := os.ReadFile(list); !strings.Contains(string(b), "a.txt") {
		t.Errorf("not written once it could be: %q", b)
	}
}

// The next pages of a last-opened list reuse its order: no file is read again.
func TestByOpenedNextPagesReadNothingAgain(t *testing.T) {
	base, _ := filepath.EvalSymlinks(t.TempDir())
	root := filepath.Join(base, "r")
	for i := 0; i < 6; i++ {
		writeAged(t, filepath.Join(root, fmt.Sprintf("f%d.txt", i)), []byte("x"))
	}
	ld, _ := Open(filepath.Join(base, "data", "i.db"))
	defer ld.Close()
	if _, err := ld.Index(root); err != nil {
		t.Fatal(err)
	}
	var reads atomic.Int64
	old := readOpened
	readOpened = func(p string) (int64, error) { reads.Add(1); return 1, nil }
	defer func() { readOpened = old }()
	if _, err := ld.ByOpened("txt", 0, 2, false); err != nil {
		t.Fatal(err)
	}
	before := reads.Load()
	seen := 0
	for off := 2; off < 6; off += 2 {
		r, _ := ld.ByOpened("txt", off, 2, false)
		seen += len(r.Hits)
	}
	if reads.Load() != before || seen != 4 {
		t.Errorf("%d more reads, %d files on the next pages", reads.Load()-before, seen)
	}
}

// Two walks never run at once: a new one stops the one running, and its
// progress names the place it walks.
func TestJunkWalksOneAtATime(t *testing.T) {
	base, _ := filepath.EvalSymlinks(t.TempDir())
	a, b := filepath.Join(base, "A"), filepath.Join(base, "B")
	for i := 0; i < 400; i++ {
		os.MkdirAll(filepath.Join(a, fmt.Sprint(i), "x"), 0o755)
		os.WriteFile(filepath.Join(a, fmt.Sprint(i), ".DS_Store"), []byte("x"), 0o644)
	}
	os.MkdirAll(b, 0o755)
	os.WriteFile(filepath.Join(b, ".DS_Store"), []byte("x"), 0o644)
	ld, _ := Open(filepath.Join(base, "data", "i.db"))
	defer ld.Close()
	var wg sync.WaitGroup
	wg.Add(1)
	go func() { defer wg.Done(); ld.Junk(a) }()
	for i := 0; i < 1000 && ld.JunkFound(0).Root != a; i++ {
		time.Sleep(time.Millisecond) // A's walk has begun (or is over)
	}
	got, _ := ld.Junk(b)
	wg.Wait()
	if len(got) != 1 || got[0].Path != filepath.Join(b, ".DS_Store") {
		t.Errorf("B's walk found %v", got)
	}
	if p := ld.JunkFound(0); p.Running || (p.Root != a && p.Root != b) {
		t.Errorf("progress after: %+v", p)
	}
	ld.Junk(b)
	if p := ld.JunkFound(0); p.Root != b || p.Unreadable != 0 {
		t.Errorf("progress after B: %+v", p)
	}
}

// What a walk can't read is counted: its list may be incomplete, and says so.
func TestAnUnreadableFolderIsCounted(t *testing.T) {
	notOnWindows(t, "chmod does not take read access away")
	if os.Geteuid() == 0 {
		t.Skip("root reads every folder")
	}
	base, _ := filepath.EvalSymlinks(t.TempDir())
	locked := filepath.Join(base, "r", "Locked")
	os.MkdirAll(locked, 0o755)
	os.Chmod(locked, 0)
	defer os.Chmod(locked, 0o755)
	ld, _ := Open(filepath.Join(base, "data", "i.db"))
	defer ld.Close()
	ld.Junk(filepath.Join(base, "r"))
	if p := ld.JunkFound(0); p.Unreadable == 0 {
		t.Errorf("nothing counted as unreadable: %+v", p)
	}
}
