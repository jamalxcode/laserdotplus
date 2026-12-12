package core

import (
	"reflect"
	"slices"
	"testing"
)

func hitsOf(t *testing.T, ld *Laserdot, q string) []Hit {
	t.Helper()
	r, err := ld.Search(q, DefaultSearchOptions)
	if err != nil {
		t.Fatalf("%s: %v", q, err)
	}
	return r.Hits
}

func hitNames(hs []Hit) []string {
	out := []string{}
	for _, h := range hs {
		out = append(out, h.Name)
	}
	return out
}

// Plain words also find files by their own details (0.1.36): an artist, an
// album, a title — with the detail that matched, and after name matches.
func TestPlainWordsFindTheDetailsInsideFiles(t *testing.T) {
	lib := snapLibrary(t)
	ld := mustOpen(t, lib.db)
	defer ld.Close()
	ld.Index(lib.root)

	got := hitNames(hitsOf(t, ld, "fairouz"))
	slices.Sort(got)
	expect(t, got, "concert.mkv", "song.flac", "song.mp3")
	for _, h := range hitsOf(t, ld, "fairouz") {
		if h.Why == nil || h.Why.Field != "artist" || h.Why.Value != "fairouz" {
			t.Errorf("%s: why = %+v, want artist fairouz", h.Name, h.Why)
		}
		if len(h.Match) != 0 {
			t.Errorf("%s: nothing in the name matched, got %v", h.Name, h.Match)
		}
	}
	got = hitNames(hitsOf(t, ld, "baalbek"))
	slices.Sort(got)
	expect(t, got, "song.flac", "song.mp3")
	// A name match ranks before a detail match ("Big Trip" is trip.mp4's
	// title as well as its name; nothing else is called trip).
	if hs := hitsOf(t, ld, "trip"); len(hs) == 0 || hs[0].Name != "trip.mp4" || hs[0].Why != nil {
		t.Errorf("trip: %v", hitNames(hs))
	}
	// Negated, the detail counts too.
	for _, n := range hitNames(hitsOf(t, ld, "song -fairouz")) {
		t.Errorf("-fairouz kept %s", n)
	}
	// Wildcards are names only.
	expect(t, hitNames(hitsOf(t, ld, "fairouz*")))
}

// The matched letters come back as rune ranges of the name as written.
func TestMatchedLettersAreMarked(t *testing.T) {
	lib := snapLibrary(t)
	ld := mustOpen(t, lib.db)
	defer ld.Close()
	ld.Index(lib.root)
	for _, c := range []struct {
		q, name string
		want    [][2]int
	}{
		{"march invoice", "invoice-march.txt", [][2]int{{0, 7}, {8, 13}}},
		{"REPORT final", "report final.md", [][2]int{{0, 6}, {7, 12}}},
		{"فاتوره", "فاتورة ٢٠٢٤.txt", [][2]int{{0, 6}}},
		{"2024 فاتورة", "فاتورة ٢٠٢٤.txt", [][2]int{{0, 6}, {7, 11}}},
		{"invoce", "invoice-march.txt", [][2]int{{0, 7}}}, // a typo: the letters it matched
	} {
		var found *Hit
		for _, h := range hitsOf(t, ld, c.q) {
			if h.Name == c.name {
				found = &h
				break
			}
		}
		if found == nil {
			t.Errorf("%s: %s not found", c.q, c.name)
			continue
		}
		if !reflect.DeepEqual(found.Match, c.want) {
			t.Errorf("%s: match %v, want %v", c.q, found.Match, c.want)
		}
	}
}
