package core

import (
	"bytes"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"testing"
	"time"

	"github.com/jamalxcode/laserdotplus/internal/index"
)

// The owner's "click any detail to see more like it": every fact the details
// panel links is a search that finds the file itself.
func TestEveryDetailLinkFindsItsFile(t *testing.T) {
	base, _ := filepath.EvalSymlinks(t.TempDir())
	lib := filepath.Join(base, "lib")
	names, _ := os.ReadDir(filepath.Join("..", "media", "testdata"))
	var files []string
	for _, n := range names {
		if n.IsDir() || filepath.Ext(n.Name()) == ".sh" || n.Name() == "truncated.mp4" {
			continue
		}
		p := filepath.Join(lib, n.Name())
		writeAged(t, p, corpus(t, n.Name()))
		files = append(files, p)
	}
	writeAged(t, filepath.Join(lib, "sales.csv"), []byte("region,amount\nnorth,1\n"))
	files = append(files, filepath.Join(lib, "sales.csv"))
	ld, _ := Open(filepath.Join(base, "i.db"))
	defer ld.Close()
	if _, err := ld.Index(lib); err != nil {
		t.Fatal(err)
	}
	linked := map[string]bool{}
	for _, p := range files {
		d, err := ld.Details(p)
		if err != nil {
			t.Fatal(err)
		}
		for _, s := range d.Sections {
			for _, r := range s.Rows {
				if r.Filter == "" {
					continue
				}
				linked[r.Key] = true
				res, err := ld.Search(r.Filter, SearchOptions{Page: index.Page{Limit: 1000}})
				if err != nil {
					t.Errorf("%s %s: %q: %v", filepath.Base(p), r.Key, r.Filter, err)
					continue
				}
				if !slices.ContainsFunc(res.Hits, func(h Hit) bool { return h.Path == p }) {
					t.Errorf("%s %s: %q does not find it", filepath.Base(p), r.Key, r.Filter)
				}
			}
		}
	}
	for _, k := range []string{"dates.modified", "general.duration", "general.dimensions", "video.codec", "video.resolution",
		"audio.codec", "tags.artist", "tags.album", "data.column"} {
		if !linked[k] {
			t.Errorf("%s is never a link (linked: %v)", k, linked)
		}
	}
}

func groupLabels(gs []Group) []string {
	out := []string{}
	for _, g := range gs {
		out = append(out, g.Label)
	}
	return out
}

// The list in groups (the owner chose "group headings"): each heading with
// its count, size and first files, and a search that narrows to it.
func TestGroupsSplitTheResults(t *testing.T) {
	lib := snapLibrary(t)
	ld := mustOpen(t, lib.db)
	defer ld.Close()
	ld.Index(lib.root)

	gs, err := ld.Groups("-kind:folder", "kind", 2)
	if err != nil {
		t.Fatal(err)
	}
	expect(t, groupLabels(gs), "document", "video", "audio", "image")
	if gs[1].Count != 4 || len(gs[1].Files) != 2 || gs[1].Token != "kind:video" {
		t.Errorf("videos: %+v", gs[1])
	}
	// Each group's token finds exactly its files.
	for _, g := range gs {
		if n := uint64(len(hitsOf(t, ld, "-kind:folder "+g.Token))); n != g.Count {
			t.Errorf("%s: %d found, %d in the group", g.Token, n, g.Count)
		}
	}
	// By a detail: the files without it come last, with no token.
	gs, _ = ld.Groups("kind:audio OR kind:video", "artist", 10)
	if len(gs) != 2 || gs[0].Label != "Fairouz" || gs[0].Count != 3 || gs[1].Token != "" || gs[1].Count != 3 {
		t.Errorf("by artist: %+v", gs)
	}
	// By file type and by camera (every choice of the app's picker works).
	gs, _ = ld.Groups("kind:video", "ext", 10)
	if n := groupCount(gs); n != 4 || len(gs) < 2 || gs[0].Token == "" {
		t.Errorf("by type: %+v", gs)
	}
	for _, by := range GroupBys {
		if _, err := ld.Groups("", by, 1); err != nil {
			t.Errorf("by %s: %v", by, err)
		}
	}
	// By folder and by month.
	gs, _ = ld.Groups("kind:video", "folder", 1)
	if len(gs) != 1 || filepath.Base(gs[0].Label) != "Movies" || gs[0].Count != 4 {
		t.Errorf("by folder: %+v", gs)
	}
	gs, _ = ld.Groups("-kind:folder", "month", 1)
	if len(gs) != 1 || len(hitsOf(t, ld, "-kind:folder "+gs[0].Token)) == 0 {
		t.Errorf("by month: %+v", gs)
	}
	if _, err := ld.Groups("", "nonsense", 1); err == nil {
		t.Error("grouping by an unknown detail is refused")
	}
}

// What a folder holds, without opening it.
func TestAFolderIsSummed(t *testing.T) {
	lib := snapLibrary(t)
	ld := mustOpen(t, lib.db)
	defer ld.Close()
	ld.Index(lib.root)
	s, err := ld.SummarizeFolder(lib.root)
	if err != nil {
		t.Fatal(err)
	}
	if s.Files != 12 || s.Folders != 5 || s.Kinds[0].Kind != "video" || s.Biggest[0].Name != "trip.mp4" && s.Biggest[0].Name != "concert.mkv" {
		t.Errorf("%+v", s)
	}
	if !slices.ContainsFunc(s.Top, func(d DetailCount) bool { return d.Field == "artist" && d.Value == "fairouz" && d.Count == 3 }) {
		t.Errorf("top details: %+v", s.Top)
	}
	if s.Oldest == 0 || s.Newest < s.Oldest {
		t.Errorf("dates: %d %d", s.Oldest, s.Newest)
	}
	if _, err := ld.SummarizeFolder(filepath.Join(lib.root, "Music/song.mp3")); err == nil {
		t.Error("a file is not a folder")
	}
}

// Files that don't fit their folder: a video among photos, an SD video
// among 4K ones, a file far bigger than its siblings.
func TestOddOnesOut(t *testing.T) {
	base, _ := filepath.EvalSymlinks(t.TempDir())
	lib := filepath.Join(base, "lib")
	for i := range 7 {
		writeAged(t, filepath.Join(lib, "Photos", fmt.Sprintf("IMG_%04d.jpg", i)), corpus(t, "base.jpg"))
		writeAged(t, filepath.Join(lib, "Films", fmt.Sprintf("film %d.mp4", i)), corpus(t, "h264_4k.mp4"))
		writeAged(t, filepath.Join(lib, "Data", fmt.Sprintf("part %d.bin", i)), bytes.Repeat([]byte("d"), 200<<10))
	}
	writeAged(t, filepath.Join(lib, "Photos", "clip.mp4"), corpus(t, "vp9.webm"))
	writeAged(t, filepath.Join(lib, "Films", "old.mkv"), corpus(t, "pal.mkv"))
	writeAged(t, filepath.Join(lib, "Data", "huge.bin"), bytes.Repeat([]byte("d"), 8<<20))
	ld, _ := Open(filepath.Join(base, "i.db"))
	defer ld.Close()
	ld.Index(lib)
	odd, err := ld.OddOnesOut("")
	if err != nil {
		t.Fatal(err)
	}
	got := map[string]string{}
	for _, o := range odd {
		got[o.Name] = o.Reason + " " + o.Detail + " " + o.Own
	}
	want := map[string]string{"clip.mp4": "kind image video", "old.mkv": "resolution 4k sd", "huge.bin": "bigger 40 "}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got %v, want %v", got, want)
	}
	if odd, _ := ld.OddOnesOut("Nowhere"); len(odd) != 0 {
		t.Errorf("a drive not plugged in has nothing: %v", odd)
	}
}

// Related files: the same album and artist, the files next to it.
func TestRelatedFiles(t *testing.T) {
	lib := snapLibrary(t)
	ld := mustOpen(t, lib.db)
	defer ld.Close()
	ld.Index(lib.root)
	rel, err := ld.Related(filepath.Join(lib.root, "Music/song.mp3"))
	if err != nil {
		t.Fatal(err)
	}
	reasons := map[string]string{}
	for _, r := range rel {
		reasons[r.Name] = r.Reason
	}
	if reasons["song.flac"] != "album" || reasons["concert.mkv"] == "" {
		t.Errorf("%v", reasons)
	}
	if _, self := reasons["song.mp3"]; self || len(rel) > MaxRelated {
		t.Errorf("not itself, at most %d: %v", MaxRelated, reasons)
	}
	rel, _ = ld.Related(filepath.Join(lib.root, "Docs/report-2024.md"))
	if len(rel) == 0 || rel[0].Reason != "folder" {
		t.Errorf("next to it: %+v", rel)
	}
}

// Pictures that look alike: resized and re-saved copies, not another picture.
func TestLooksLikeThis(t *testing.T) {
	base, _ := filepath.EvalSymlinks(t.TempDir())
	lib := filepath.Join(base, "lib")
	for _, n := range []string{"mandel.png", "mandel_small.jpg", "mandel_thumb.jpg", "other.jpg"} {
		writeAged(t, filepath.Join(lib, "pics", n), corpus(t, "dupes/"+n))
	}
	ld, _ := Open(filepath.Join(base, "i.db"))
	defer ld.Close()
	ld.Index(lib)
	l, err := ld.LooksLike(filepath.Join(lib, "pics", "mandel.png"), "")
	if err != nil {
		t.Fatal(err)
	}
	var names []string
	for _, h := range l.Hits {
		names = append(names, h.Name)
	}
	slices.Sort(names)
	expect(t, names, "mandel_small.jpg", "mandel_thumb.jpg")
	if !l.Done || l.Checked != 4 || l.Total != 4 {
		t.Errorf("checked %d of %d, done %v", l.Checked, l.Total, l.Done)
	}
	// Related: the look-alikes beside it come first.
	rel, err := ld.Related(filepath.Join(lib, "pics", "mandel_small.jpg"))
	if err != nil || len(rel) == 0 || rel[0].Reason != "looks" {
		t.Errorf("related to a picture: %+v %v", rel, err)
	}
	// While the writer is busy (indexing), related files still come at once.
	ld.wmu.Lock()
	done := make(chan []RelatedHit)
	go func() {
		r, _ := ld.Related(filepath.Join(lib, "pics", "mandel.png"))
		done <- r
	}()
	select {
	case r := <-done:
		if len(r) == 0 || r[0].Reason != "looks" {
			t.Errorf("related while indexing: %+v", r)
		}
	case <-time.After(5 * time.Second):
		t.Error("related waited for the writer")
	}
	ld.wmu.Unlock()
	// The second time, from the kept fingerprints.
	if l2, _ := ld.LooksLike(filepath.Join(lib, "pics", "mandel.png"), "local"); len(l2.Hits) != 2 {
		t.Errorf("again: %+v", l2)
	}
	if _, err := ld.LooksLike(filepath.Join(lib, "nothing.jpg"), ""); err == nil {
		t.Error("a missing picture is an error")
	}
}

func groupCount(gs []Group) (n uint64) {
	for _, g := range gs {
		n += g.Count
	}
	return n
}

// Related on a drive reads no picture (0.1.39): look-alikes come only from
// fingerprints already saved — none at first, then those Looks Like saved.
func TestRelatedOnADriveReadsNoPictures(t *testing.T) {
	m := newMac(t)
	drive := makeDrive(t, m.vols, "Photos")
	for _, n := range []string{"mandel.png", "mandel_small.jpg", "other.jpg"} {
		writeAged(t, filepath.Join(drive, "pics", n), corpus(t, "dupes/"+n))
	}
	if _, err := m.ld.CreateDriveIndex(drive, DriveOptions{}); err != nil {
		t.Fatal(err)
	}
	target := filepath.Join(drive, "pics", "mandel.png")
	looks := func() []string {
		rel, err := m.ld.Related(target)
		if err != nil {
			t.Fatal(err)
		}
		var out []string
		for _, r := range rel {
			if r.Reason == "looks" {
				out = append(out, r.Name)
			}
		}
		return out
	}
	if l := looks(); len(l) != 0 {
		t.Errorf("look-alikes without saved fingerprints means pictures were read: %v", l)
	}
	if _, err := m.ld.LooksLike(target, "Photos"); err != nil {
		t.Fatal(err)
	}
	if l := looks(); !slices.Contains(l, "mandel_small.jpg") || slices.Contains(l, "other.jpg") {
		t.Errorf("the saved fingerprints find the look-alike: %v", l)
	}
}
