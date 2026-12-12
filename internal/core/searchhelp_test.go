package core

import (
	"bytes"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

// A Mac folder with some of a drive's files: one the same, one changed,
// one only here.
func compareSetup(t *testing.T) *mac {
	t.Helper()
	m := newMac(t)
	drive := makeDrive(t, m.vols, "Archive")
	if _, err := m.ld.CreateDriveIndex(drive, DriveOptions{}); err != nil {
		t.Fatal(err)
	}
	home := filepath.Join(m.base, "home/Backup")
	writeAged(t, filepath.Join(home, "Films/trip.mp4"), corpus(t, "hevc10_pq.mp4"))
	writeAged(t, filepath.Join(home, "Docs/notes.txt"), bytes.Repeat([]byte("n"), 11))
	writeAged(t, filepath.Join(home, "Docs/extra.txt"), []byte("e"))
	if _, err := m.ld.Index(home); err != nil {
		t.Fatal(err)
	}
	return m
}

func TestComparingTwoPlaces(t *testing.T) {
	m := compareSetup(t)
	c, err := m.ld.Compare("Archive", "local", "", CompareOnlyA, 100)
	if err != nil {
		t.Fatal(err)
	}
	if c.OnlyA != 23 || c.Both != 1 || c.OnlyB != 2 {
		t.Errorf("only on the drive %d, both %d, only here %d", c.OnlyA, c.Both, c.OnlyB)
	}
	if len(c.Files) != 23 || c.Files[0].Name != "concert.mkv" || c.Files[0].Volume == nil || *c.Files[0].Volume != "Archive" {
		t.Errorf("biggest first, on the drive: %v", hitNames(c.Files))
	}
	c, _ = m.ld.Compare("archive", "local", "kind:video volume:local", CompareBoth, 100)
	if c.OnlyA != 1 || c.Both != 1 || c.OnlyB != 0 {
		t.Errorf("videos: %+v", c)
	}
	expect(t, hitNames(c.Files), "trip.mp4")
	c, _ = m.ld.Compare("Archive", "local", "", CompareOnlyB, 1)
	if len(c.Files) != 1 || c.Files[0].Name != "notes.txt" || c.Files[0].Volume != nil || c.Bytes != 12 {
		t.Errorf("only here, one listed, bytes of both: %v %d", hitNames(c.Files), c.Bytes)
	}
	if _, err := m.ld.Compare("Nowhere", "local", "", CompareOnlyA, 10); err == nil {
		t.Error("a drive that is not plugged in")
	}
}

func TestFindSimilar(t *testing.T) {
	m := compareSetup(t)
	q, err := m.ld.Similar(filepath.Join(m.vols, "Archive/Films/trip.mp4"))
	if err != nil || !strings.HasPrefix(q, "kind:video duration:") {
		t.Fatalf("%q %v", q, err)
	}
	// Both copies of the film, and no other kind of file (the test concert
	// is as long as the test film).
	got := dnames(t, m.ld, q)
	if n := strings.Count(strings.Join(got, " "), "trip.mp4"); n != 2 || slices.ContainsFunc(got, func(n string) bool { return !strings.HasSuffix(n, ".mp4") && !strings.HasSuffix(n, ".mkv") }) {
		t.Errorf("%v", got)
	}
	q, _ = m.ld.Similar(filepath.Join(m.base, "home/Backup/Docs/notes.txt"))
	if !strings.HasPrefix(q, "ext:txt fsize:") {
		t.Errorf("%q", q)
	}
	if q, _ := m.ld.Similar(filepath.Join(m.base, "home/Backup/Docs")); !strings.HasPrefix(q, "in:") {
		t.Errorf("a folder: %q", q)
	}
	if _, err := m.ld.Similar("/nowhere/x.txt"); err == nil {
		t.Error("not indexed")
	}
}

func TestWhenNothingMatchesSayWhatToDrop(t *testing.T) {
	m := compareSetup(t)
	if n := m.ld.count("invoice kind:video -kind:folder"); n != 0 {
		t.Fatal(n)
	}
	r := m.ld.RelaxQuery("invoice kind:video -kind:folder", []string{"-kind:folder"})
	// Most results first.
	if len(r) != 2 || r[0].Removed != "invoice" || r[0].Count != 3 ||
		r[1].Removed != "kind:video" || r[1].Query != "invoice -kind:folder" || r[1].Count != 1 {
		t.Errorf("%+v", r)
	}
	for _, x := range r {
		if x.Removed == "-kind:folder" {
			t.Error("the window's own part is kept")
		}
	}
	if r := m.ld.RelaxQuery("zzzz", nil); len(r) != 0 {
		t.Errorf("one word: nothing to drop: %+v", r)
	}
	// A phrase of words is one part.
	r = m.ld.RelaxQuery("notes over 1 gb", nil)
	if len(r) != 1 || r[0].Removed != "over 1 gb" || r[0].Count != 2 {
		t.Errorf("%+v", r)
	}
}

func TestSuggestionsWhileTyping(t *testing.T) {
	m := compareSetup(t)
	labels := func(s []Suggestion) []string {
		out := []string{}
		for _, x := range s {
			out = append(out, x.Insert)
		}
		return out
	}
	s := m.ld.Suggest("kind:vi", 7, "")
	if len(s) != 1 || s[0].Insert != "kind:video" || s[0].Count != 3 || s[0].Start != 0 || s[0].End != 7 {
		t.Errorf("%+v", s)
	}
	// Counts follow the place.
	if s := m.ld.Suggest("trip kind:vi", 12, "volume:local"); len(s) != 1 || s[0].Count != 1 || s[0].Start != 5 {
		t.Errorf("%+v", s)
	}
	if s := m.ld.Suggest("re", 2, ""); !slices.Contains(labels(s), "res:") {
		t.Errorf("%v", labels(s))
	}
	if s := m.ld.Suggest("fair", 4, ""); !slices.Contains(labels(s), "artist:fairouz") {
		t.Errorf("%v", labels(s))
	}
	if s := m.ld.Suggest("-artist:fa", 10, ""); len(s) != 1 || s[0].Insert != "-artist:fairouz" {
		t.Errorf("negated: %+v", s)
	}
	for _, x := range m.ld.Suggest("res:", 4, "") {
		if x.Count == 0 || !strings.HasPrefix(x.Insert, "res:") {
			t.Errorf("%+v", x)
		}
	}
	if s := m.ld.Suggest("x", 1, ""); len(s) != 0 {
		t.Errorf("one letter: %v", s)
	}
}
