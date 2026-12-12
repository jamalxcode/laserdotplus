package core

import (
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

// Range sliders: every file is in one bar, and a bar's range finds its files.
func TestHistogramsCoverTheFiles(t *testing.T) {
	lib := snapLibrary(t)
	ld := mustOpen(t, lib.db)
	defer ld.Close()
	ld.Index(lib.root)

	for _, field := range HistogramFields {
		h, err := ld.Histogram("-kind:folder", field)
		if err != nil {
			t.Fatal(field, err)
		}
		if len(h.Bins) == 0 || h.Total == 0 {
			t.Fatalf("%s: %+v", field, h)
		}
		var sum uint64
		for _, b := range h.Bins {
			sum += b.Count
			if b.Count == 0 {
				continue
			}
			// Bars share their edges (a filter's range takes both ends), so a
			// bar's search finds at least its own files.
			if n := uint64(len(hitsOf(t, ld, "-kind:folder "+field+":"+b.Lo+".."+b.Hi))); n < b.Count {
				t.Errorf("%s %s..%s: %d found, %d in the bar", field, b.Lo, b.Hi, n, b.Count)
			}
			if b.LoText == "" || b.HiText == "" {
				t.Errorf("%s: no words for %+v", field, b)
			}
		}
		if sum != h.Total {
			t.Errorf("%s: bars hold %d of %d", field, sum, h.Total)
		}
		// All the bars together: every file with that measure.
		all := field + ":" + h.Bins[0].Lo + ".." + h.Bins[len(h.Bins)-1].Hi
		if n := uint64(len(hitsOf(t, ld, "-kind:folder "+all))); n != h.Total {
			t.Errorf("%s: %s finds %d, %d counted", field, all, n, h.Total)
		}
	}
	// Files close together: even steps, not one bar.
	if h, _ := ld.Histogram("kind:document", "fsize"); len(h.Bins) < 4 || h.Bins[0].Lo != "1b" {
		t.Errorf("close sizes: %+v", h.Bins)
	}
	// Lengths: only the videos and songs; sizes: every file.
	if h, _ := ld.Histogram("-kind:folder", "duration"); h.Total != 6 {
		t.Errorf("lengths of %d files", h.Total)
	}
	if h, _ := ld.Histogram("kind:video", "height"); h.Total != 4 {
		t.Errorf("heights of %d videos", h.Total)
	}
	if _, err := ld.Histogram("", "colour"); err == nil {
		t.Error("an unknown measure")
	}
}

// What these have in common: the two songs share their artist, album and
// folder; together the words find them both.
func TestWhatFilesHaveInCommon(t *testing.T) {
	lib := snapLibrary(t)
	ld := mustOpen(t, lib.db)
	defer ld.Close()
	ld.Index(lib.root)

	songs := []string{filepath.Join(lib.root, "Music/song.flac"), filepath.Join(lib.root, "Music/song.mp3")}
	sh, err := ld.Common(songs)
	if err != nil {
		t.Fatal(err)
	}
	fields := map[string]string{}
	var toks []string
	for _, s := range sh {
		fields[s.Field] = s.Value
		toks = append(toks, s.Token)
	}
	if fields["kind"] != "audio" || fields["artist"] == "" || fields["album"] == "" || fields["folder"] == "" {
		t.Errorf("songs share %+v", sh)
	}
	if _, ok := fields["ext"]; ok {
		t.Error("flac and mp3 are not one type")
	}
	got := names(hitsOf(t, ld, strings.Join(toks, " ")))
	if !slices.Contains(got, "song.flac") || !slices.Contains(got, "song.mp3") {
		t.Errorf("%v finds %v", toks, got)
	}
	// Videos of one folder: kind and folder, no artist.
	sh, _ = ld.Common([]string{filepath.Join(lib.root, "Movies/trip.mp4"), filepath.Join(lib.root, "Movies/hdr.mp4")})
	fields = map[string]string{}
	for _, s := range sh {
		fields[s.Field] = s.Value
	}
	if fields["kind"] != "video" || fields["ext"] != "mp4" || fields["artist"] != "" {
		t.Errorf("videos share %+v", sh)
	}
	if _, err := ld.Common(songs[:1]); err == nil {
		t.Error("one file has nothing in common")
	}
}

// Similar by…: each way gives a search that finds the file itself, or says
// why it can't.
func TestSimilarByEachWay(t *testing.T) {
	lib := snapLibrary(t)
	ld := mustOpen(t, lib.db)
	defer ld.Close()
	ld.Index(lib.root)

	flac := filepath.Join(lib.root, "Music/song.flac")
	q, err := ld.SimilarBy(flac, "length")
	if err != nil || !strings.HasPrefix(q, "duration:") {
		t.Fatalf("%q %v", q, err)
	}
	if got := names(hitsOf(t, ld, q)); !slices.Contains(got, "song.mp3") || !slices.Contains(got, "song.flac") {
		t.Errorf("same length: %v", got)
	}
	q, _ = ld.SimilarBy(flac, "size")
	if got := names(hitsOf(t, ld, q)); !slices.Contains(got, "song.flac") {
		t.Errorf("same size %q: %v", q, got)
	}
	q, _ = ld.SimilarBy(filepath.Join(lib.root, "Docs/report final.md"), "name")
	if got := names(hitsOf(t, ld, q)); q != "report" || !slices.Contains(got, "report-2024.md") {
		t.Errorf("name family %q: %v", q, got)
	}
	if _, err := ld.SimilarBy(filepath.Join(lib.root, "Docs/invoice-march.txt"), "place"); err == nil {
		t.Error("a text file says no place")
	}
	if _, err := ld.SimilarBy(filepath.Join(lib.root, "Docs/invoice-march.txt"), "length"); err == nil {
		t.Error("a text file has no length")
	}
	if q, _ := ld.SimilarBy(flac, "type"); !strings.HasPrefix(q, "kind:audio duration:") {
		t.Errorf("type is the one guess: %q", q)
	}
	img := filepath.Join(lib.root, "Photos/IMG_0001.jpg")
	if q, err := ld.SimilarBy(img, "shoot"); err == nil && !slices.Contains(names(hitsOf(t, ld, q)), "IMG_0001.jpg") {
		t.Errorf("same shoot %q", q)
	}
	if q, err := ld.SimilarBy(img, "place"); err == nil && !slices.Contains(names(hitsOf(t, ld, q)), "IMG_0001.jpg") {
		t.Errorf("same place %q", q)
	}
}

func TestNameFamily(t *testing.T) {
	for name, want := range map[string]string{
		"holiday 2019.mp4":        "holiday 2019",
		"holiday_2019 (1).mp4":    "holiday 2019",
		"Holiday 2019 final.mov":  "holiday 2019",
		"IMG_0001.jpg":            "img",
		"Report v2 copy.docx":     "report",
		"12.txt":                  "",
		"Fairouz - Live 1975.mp3": "fairouz live 1975",
	} {
		if got := strings.Join(nameFamily(name), " "); got != want {
			t.Errorf("%s: %q, want %q", name, got, want)
		}
	}
}

func names(hs []Hit) []string {
	out := make([]string, len(hs))
	for i, h := range hs {
		out[i] = h.Name
	}
	return out
}
