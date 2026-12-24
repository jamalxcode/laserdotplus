package core

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// Groups for a folder on one drive: the other places, where that folder is
// not, are skipped, not an error for the whole view.
func TestGroupsForAFolderOnOneDrive(t *testing.T) {
	m := newMac(t)
	camera := makeDrive(t, m.vols, "Camera")
	makeDrive(t, m.vols, "Card")
	for _, d := range []string{"Camera", "Card"} {
		if _, err := m.ld.CreateDriveIndex(filepath.Join(m.vols, d), DriveOptions{ForceOffDrive: true}); err != nil {
			t.Fatal(err)
		}
	}
	gs, err := m.ld.Groups("in:"+quoteValue(filepath.Join(camera, "Docs")), "ext", 5)
	if err != nil {
		t.Fatal(err)
	}
	n := 0
	for _, g := range gs {
		n += int(g.Count)
	}
	if n != 22 {
		t.Errorf("%d files grouped, want the 22 in Camera/Docs", n)
	}
}

// A drive's junk list is untrusted: entries outside the drive, or files that
// are not junk, are never listed.
func TestADrivesJunkListStaysOnTheDrive(t *testing.T) {
	m := newMac(t)
	card := makeDrive(t, m.vols, "Card")
	if _, err := m.ld.CreateDriveIndex(card, DriveOptions{}); err != nil {
		t.Fatal(err)
	}
	outside := filepath.Join(m.base, "Personal", ".DS_Store")
	writeAged(t, outside, []byte("x"))
	writeAged(t, filepath.Join(card, "Photos", ".DS_Store"), []byte("x"))
	list := strings.Join([]string{
		"../../Personal/.DS_Store", // outside the drive
		outside,                    // absolute
		"Docs/notes.txt",           // not junk
		"Photos/.DS_Store",         // the one real entry
	}, "\n") + "\n"
	if err := os.WriteFile(filepath.Join(card, ".laserdot", junkListFile), []byte(list), 0o600); err != nil {
		t.Fatal(err)
	}
	m.ld.jn.mu.Lock()
	delete(m.ld.jn.lists, filepath.Join(card, ".laserdot", junkListFile))
	m.ld.jn.mu.Unlock()
	got := []string{}
	for _, j := range m.ld.JunkIndexed("") {
		if j.Why == "system" {
			got = append(got, j.Path)
		}
	}
	if len(got) != 1 || got[0] != filepath.Join(card, "Photos", ".DS_Store") {
		t.Errorf("listed %v", got)
	}
}

// A path noted on a drive that has gone by the time the notes are filed is
// dropped: never written to this Mac's own list.
func TestJunkOfAGoneDriveIsNotKeptOnThisMac(t *testing.T) {
	m := newMac(t)
	p := filepath.Join(m.vols, "Gone", "Photos", ".DS_Store")
	if _, _, ok := m.ld.junkOwner(p); ok {
		t.Errorf("a path on a drive not attached was filed")
	}
	if _, _, ok := m.ld.junkOwner(filepath.Join(m.base, "home", ".DS_Store")); !ok {
		t.Errorf("this Mac's own junk was not filed")
	}
}

// A folder the index has no files for yet is not offered as empty when it
// holds files on the disk.
func TestAFolderWithFilesTheIndexHasNotSeenIsNotEmpty(t *testing.T) {
	base, _ := filepath.EvalSymlinks(t.TempDir())
	root := filepath.Join(base, "home")
	os.MkdirAll(filepath.Join(root, "Films"), 0o755)
	os.MkdirAll(filepath.Join(root, "Empty"), 0o755)
	ld, _ := Open(filepath.Join(base, "data", "i.db"))
	defer ld.Close()
	if _, err := ld.Index(root); err != nil {
		t.Fatal(err)
	}
	writeAged(t, filepath.Join(root, "Films", "film.mkv"), []byte("a film")) // not indexed
	writeAged(t, filepath.Join(root, "Empty", ".DS_Store"), []byte("x"))     // system files only: still empty
	got := map[string]bool{}
	for _, j := range ld.JunkIndexed(root) {
		if j.Why == "empty_folder" {
			got[filepath.Base(j.Path)] = true
		}
	}
	if got["Films"] || !got["Empty"] {
		t.Errorf("empty folders offered: %v", got)
	}
}

// A folder that can't be read is never offered as empty.
func TestAnUnreadableFolderIsNotEmpty(t *testing.T) {
	if os.Geteuid() == 0 {
		t.Skip("root reads every folder")
	}
	root := t.TempDir()
	locked := filepath.Join(root, "Locked")
	writeAged(t, filepath.Join(locked, "film.mkv"), []byte("a film"))
	os.Chmod(locked, 0o000)
	defer os.Chmod(locked, 0o755)
	for _, j := range findJunk(root, nil, nil) {
		if j.Why == "empty_folder" {
			t.Errorf("offered %s as empty", j.Path)
		}
	}
	_ = time.Now
}

// Deleting a drive's index leaves the owner's saved views, checksum list and
// history on the drive; the index and its notes go.
func TestDeletingADrivesIndexKeepsItsOtherRecords(t *testing.T) {
	m := newMac(t)
	card := makeDrive(t, m.vols, "Card")
	if _, err := m.ld.CreateDriveIndex(card, DriveOptions{}); err != nil {
		t.Fatal(err)
	}
	dir := filepath.Join(card, ".laserdot")
	for _, f := range []string{"views.json", checksumsFile, "history.json"} {
		writeAged(t, filepath.Join(dir, f), []byte("kept"))
	}
	if ok, err := m.ld.DeleteDriveIndex(card); !ok || err != nil {
		t.Fatalf("delete: %v %v", ok, err)
	}
	des, _ := os.ReadDir(dir)
	var left []string
	for _, de := range des {
		left = append(left, de.Name())
	}
	if strings.Join(left, ",") != strings.Join([]string{checksumsFile, "history.json", "views.json"}, ",") {
		t.Errorf("left on the drive: %v", left)
	}
	if _, err := os.Stat(filepath.Join(dir, "index.db")); err == nil {
		t.Error("the index is still there")
	}
}

// Two drives at the same mount point, one after the other, never share the
// last-opened dates kept in memory.
func TestOpenedDatesFollowTheDriveNotTheMount(t *testing.T) {
	m := newMac(t)
	mount := filepath.Join(m.vols, "Card")
	a := []openedPlace{{mount, "", "uuid-a"}}
	b := []openedPlace{{mount, "", "uuid-b"}}
	p := filepath.Join(mount, "film.mkv")
	ka, _ := m.ld.openedKey(a, p)
	kb, _ := m.ld.openedKey(b, p)
	if ka == kb {
		t.Errorf("both drives keep their dates under %q", ka)
	}
}
