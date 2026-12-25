package core

import (
	"bytes"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/jamalxcode/laserdotplus/internal/scan"
)

// An exact copy that no longer holds the kept copy's bytes (its fingerprint
// went stale: same size, same date, different contents) is not moved as a
// copy of it.
func TestCleanupComparesContentOfExactCopies(t *testing.T) {
	l := dupeLibrary(t)
	report, _ := l.ld.FindDuplicates(exactOnly())
	bin := filepath.Join(filepath.Dir(l.root), "removed")
	os.MkdirAll(bin, 0o755)
	req := recommended(report, CleanupDest{To: "folder", Folder: bin})
	req.Groups[0].Exact = true
	cp := req.Groups[0].Remove[0].Path
	for _, check := range []string{"quick", "full"} {
		req.Check = check
		if p := l.ld.PlanCleanup(req); len(p.Moves) != 1 {
			t.Fatalf("%s: the same bytes: %+v", check, p)
		}
	}
	fi, _ := os.Stat(cp)
	b, _ := os.ReadFile(cp)
	b[len(b)/2] ^= 0xff // in the middle: seen by both checks
	os.WriteFile(cp, b, 0o644)
	os.Chtimes(cp, fi.ModTime(), fi.ModTime())
	for _, check := range []string{"quick", "full"} {
		req.Check = check
		p := l.ld.PlanCleanup(req)
		if len(p.Moves) != 0 || len(p.Skipped) != 1 || !strings.Contains(p.Skipped[0], "no longer the same") {
			t.Errorf("%s: %+v", check, p)
		}
	}
}

// A file put in the copy's place since the scan (same name, size, date and
// contents, but another file) is left alone.
func TestCleanupNoticesAReplacedFile(t *testing.T) {
	notOnWindows(t, "the walk does not read file IDs yet")
	l := dupeLibrary(t)
	report, _ := l.ld.FindDuplicates(exactOnly())
	req := recommended(report, CleanupDest{To: "trash"})
	cp := req.Groups[0].Remove[0].Path
	if req.Groups[0].Remove[0].Inode == 0 {
		t.Fatal("the scan gives each copy's inode")
	}
	fi, _ := os.Stat(cp)
	b, _ := os.ReadFile(cp)
	tmp := cp + ".new"
	os.WriteFile(tmp, b, 0o644)
	os.Chtimes(tmp, fi.ModTime(), fi.ModTime())
	if err := os.Rename(tmp, cp); err != nil {
		t.Fatal(err)
	}
	p := l.ld.PlanCleanup(req)
	if len(p.Moves) != 0 || len(p.Skipped) != 1 || !strings.Contains(p.Skipped[0], "replaced") {
		t.Errorf("%+v", p)
	}
}

// Similar pictures: A like B and B like C, but A not like C. Not one group
// of three (which would offer C for removal as a copy of A).
func TestSimilarityDoesNotChain(t *testing.T) {
	near := map[[2]int]bool{{0, 1}: true, {1, 2}: true, {3, 4}: true, {3, 5}: true, {4, 5}: true}
	close := func(i, j int) bool { return near[[2]int{min(i, j), max(i, j)}] }
	s := make(sets, 6)
	for i := range s {
		s[i] = i
	}
	joinClose(s, len(s), [][2]int{{0, 1}, {1, 2}, {3, 4}, {4, 5}, {3, 5}}, close)
	groups := map[int][]int{}
	for i := range s {
		groups[s.find(i)] = append(groups[s.find(i)], i)
	}
	var got [][]int
	for _, g := range groups {
		got = append(got, g)
	}
	slices.SortFunc(got, func(a, b []int) int { return a[0] - b[0] })
	if want := [][]int{{0, 1}, {2}, {3, 4, 5}}; !reflect.DeepEqual(got, want) {
		t.Errorf("%v, want %v", got, want)
	}
}

// An encrypted index whose header is damaged is reported, never replaced by
// a new, empty one sealed over it.
func TestDamagedEncryptedIndexIsLeftAlone(t *testing.T) {
	m := newMac(t)
	drive := makeDrive(t, m.vols, "Private")
	if _, err := m.ld.CreateDriveIndex(drive, DriveOptions{Passphrase: "correct horse"}); err != nil {
		t.Fatal(err)
	}
	m.ld.Close()
	p := filepath.Join(drive, ".laserdot/index.db")
	b, _ := os.ReadFile(p)
	b[0] ^= 0xff
	os.WriteFile(p, b, 0o600)
	other := macAt(t, m.base, m.vols, "other")
	_, err := other.AttachDrive(drive, "correct horse")
	if err == nil || !strings.Contains(err.Error(), "damaged") {
		t.Errorf("%v", err)
	}
	other.Close()
	if after, _ := os.ReadFile(p); !bytes.Equal(after, b) {
		t.Error("the damaged index was written over")
	}
}

// A decrypted working copy left behind (a crash) is deleted by the purge;
// an attached drive's is not.
func TestPurgeDeletesLeftoverWorkingCopies(t *testing.T) {
	m := newMac(t)
	drive := makeDrive(t, m.vols, "Private")
	if _, err := m.ld.CreateDriveIndex(drive, DriveOptions{Passphrase: "correct horse"}); err != nil {
		t.Fatal(err)
	}
	dir := filepath.Join(m.base, "data/drives")
	for _, n := range []string{"work-dead.db", "work-dead.db-wal", "work-dead.db-shm"} {
		os.WriteFile(filepath.Join(dir, n), []byte("decrypted"), 0o600)
	}
	m.ld.PurgeOffDriveIndexes()
	des, _ := os.ReadDir(dir)
	var left []string
	for _, de := range des {
		left = append(left, de.Name())
	}
	if slices.ContainsFunc(left, func(n string) bool { return strings.Contains(n, "dead") }) {
		t.Errorf("left: %v", left)
	}
	if !slices.ContainsFunc(left, func(n string) bool { return strings.HasPrefix(n, "work-") }) {
		t.Errorf("the attached drive's working copy went: %v", left)
	}
	expect(t, dnames(t, m.ld, "invoice"), "invoice-march.pdf")
}

// Two drives with the same name, format and size but their own volume
// UUIDs do not share an index kept on this Mac.
func TestVolumeKeyUsesTheVolumeUUID(t *testing.T) {
	a := scan.Volume{Name: "Card", FSType: "exfat", TotalBytes: 64 << 30, UUID: "aa"}
	b := a
	b.UUID = "bb"
	if volumeKey(a) == volumeKey(b) {
		t.Error("two drives, one key")
	}
	c, d := a, b
	c.UUID, d.UUID = "", ""
	if volumeKey(c) != volumeKey(d) {
		t.Error("without a UUID: name, format and size")
	}
}

// Another drive mounted where the attached one was (swapped between two
// looks) is noticed: the old index lets go and the new drive's attaches.
func TestSwappedDriveAtTheSameMountIsNoticed(t *testing.T) {
	m := newMac(t)
	drive := makeDrive(t, m.vols, "Card")
	if _, err := m.ld.CreateDriveIndex(drive, DriveOptions{}); err != nil {
		t.Fatal(err)
	}
	m.ld.mu.Lock()
	m.ld.driveAt(drive).dev++ // as if another volume were there now
	m.ld.mu.Unlock()
	attached, gone := m.ld.SyncDrives()
	if !reflect.DeepEqual(gone, []string{drive}) || !reflect.DeepEqual(attached, []string{drive}) {
		t.Errorf("attached %v, gone %v", attached, gone)
	}
	expect(t, dnames(t, m.ld, "invoice"), "invoice-march.pdf")
}

// A damaged checksum list is said to be damaged (not "none"), and a new
// save keeps it aside instead of writing over it.
func TestDamagedChecksumListIsReported(t *testing.T) {
	m := newMac(t)
	drive := makeDrive(t, m.vols, "archive")
	if _, err := m.ld.CreateDriveIndex(drive, DriveOptions{}); err != nil {
		t.Fatal(err)
	}
	if st, _ := m.ld.ChecksumStatus(drive); st.Exists || st.Damaged {
		t.Fatalf("%+v", st)
	}
	if _, err := m.ld.SaveChecksums(drive); err != nil {
		t.Fatal(err)
	}
	p := filepath.Join(drive, ".laserdot", checksumsFile)
	b, _ := os.ReadFile(p)
	b[len(b)/2] ^= 0xff
	os.WriteFile(p, b, 0o644)
	if st, _ := m.ld.ChecksumStatus(drive); st.Exists || !st.Damaged {
		t.Errorf("%+v", st)
	}
	if _, err := m.ld.SaveChecksums(drive); err != nil {
		t.Fatal(err)
	}
	if kept, _ := os.ReadFile(p + ".damaged"); !bytes.Equal(kept, b) {
		t.Error("the damaged list was not kept aside")
	}
	if st, _ := m.ld.ChecksumStatus(drive); !st.Exists || st.Damaged {
		t.Errorf("%+v", st)
	}
}

// One save or check at a time: a second is refused, not run over the first.
func TestOneChecksumJobAtATime(t *testing.T) {
	m := newMac(t)
	drive := makeDrive(t, m.vols, "archive")
	if _, err := m.ld.CreateDriveIndex(drive, DriveOptions{}); err != nil {
		t.Fatal(err)
	}
	m.ld.ck.busy.Store(true) // one is running
	if _, err := m.ld.SaveChecksums(drive); err != ErrChecksumsBusy {
		t.Errorf("save: %v", err)
	}
	if _, err := m.ld.CheckChecksums(drive); err != ErrChecksumsBusy {
		t.Errorf("check: %v", err)
	}
	m.ld.ck.busy.Store(false)
	if _, err := m.ld.SaveChecksums(drive); err != nil {
		t.Error(err)
	}
}
