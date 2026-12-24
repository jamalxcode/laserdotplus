package core

import (
	"fmt"
	"path/filepath"
	"testing"
	"time"
)

// The details panel: a video's tracks and a data file's columns, read on request.
func TestDetailsDescribeAFile(t *testing.T) {
	base, _ := filepath.EvalSymlinks(t.TempDir())
	writeAged(t, filepath.Join(base, "trip.mp4"), corpus(t, "h264_4k.mp4"))
	writeAged(t, filepath.Join(base, "sales.csv"), []byte("region,amount\nnorth,1\n"))
	ld, _ := Open(filepath.Join(base, "i.db"))
	defer ld.Close()
	d, err := ld.Details(filepath.Join(base, "trip.mp4"))
	if err != nil || d.Kind != "video" {
		t.Fatalf("%v %+v", err, d)
	}
	has := func(d *FileDetails, section, key, value string) bool {
		for _, s := range d.Sections {
			for _, r := range s.Rows {
				if s.ID == section && r.Key == key && (value == "" || r.Value == value) {
					return true
				}
			}
		}
		return false
	}
	if !has(d, "video", "video.codec", "h264") || !has(d, "general", "general.dimensions", "3840 × 2160") || !has(d, "audio", "audio.codec", "") {
		t.Errorf("%+v", d.Sections)
	}
	d, _ = ld.Details(filepath.Join(base, "sales.csv"))
	if !has(d, "data", "data.column", "region  ·  text") || !has(d, "data", "data.rows", "1") {
		t.Errorf("%+v", d.Sections)
	}
	// Every file and folder: its dates, first.
	if !has(d, "dates", "dates.modified", "") || d.Sections[0].ID != "dates" {
		t.Errorf("dates: %+v", d.Sections)
	}
	if f, _ := ld.Details(base); f == nil || !has(f, "dates", "dates.modified", "") {
		t.Errorf("a folder's dates: %+v", f)
	}
}

// The dates of the rows on screen, in one request; a file that is gone is left out.
func TestFileTimesOfSeveralFiles(t *testing.T) {
	base, _ := filepath.EvalSymlinks(t.TempDir())
	writeAged(t, filepath.Join(base, "a.txt"), []byte("a"))
	writeAged(t, filepath.Join(base, "b.txt"), []byte("b"))
	ld, _ := Open(filepath.Join(base, "i.db"))
	defer ld.Close()
	got := ld.FileTimes([]string{filepath.Join(base, "a.txt"), filepath.Join(base, "gone.txt"), filepath.Join(base, "b.txt")})
	if len(got) != 2 || got[0].Modified == 0 || got[1].Path != filepath.Join(base, "b.txt") {
		t.Errorf("%+v", got)
	}
}

// The app's change watch: answers at once when the count moved, else waits.
func TestWaitChangeAnswersWhenTheIndexChanges(t *testing.T) {
	base, _ := filepath.EvalSymlinks(t.TempDir())
	ld, _ := Open(filepath.Join(base, "i.db"))
	defer ld.Close()
	now := ld.Changes()
	if got := ld.WaitChange(now+1, time.Second); got != now {
		t.Errorf("a different count answers at once: %d", got)
	}
	go func() { time.Sleep(100 * time.Millisecond); ld.changes.Add(1) }()
	if got := ld.WaitChange(now, 5*time.Second); got != now+1 {
		t.Errorf("waited for a change, got %d", got)
	}
}

// The whole search by last opened: every match counts, not a page.
func TestByOpenedOrdersEveryMatch(t *testing.T) {
	base, _ := filepath.EvalSymlinks(t.TempDir())
	root := filepath.Join(base, "r")
	for _, n := range []string{"a.txt", "b.txt", "c.txt"} {
		writeAged(t, filepath.Join(root, n), []byte(n))
	}
	ld, _ := Open(filepath.Join(base, "data", "i.db"))
	defer ld.Close()
	if _, err := ld.Index(root); err != nil {
		t.Fatal(err)
	}
	r, err := ld.ByOpened("txt", 0, 2, false)
	if err != nil || len(r.Hits) != 2 || r.Total != 3 {
		t.Fatalf("%v %+v", err, r)
	}
	if more, _ := ld.ByOpened("txt", 2, 2, false); len(more.Hits) != 1 {
		t.Errorf("second page: %+v", more)
	}
}

// Past the matches put in last-opened order, the rest still come (the count
// is the whole search's), each once.
func TestByOpenedKeepsEveryMatchPastTheCap(t *testing.T) {
	base, _ := filepath.EvalSymlinks(t.TempDir())
	root := filepath.Join(base, "r")
	for i := 0; i < 7; i++ {
		writeAged(t, filepath.Join(root, fmt.Sprintf("f%d.txt", i)), []byte("x"))
	}
	ld, _ := Open(filepath.Join(base, "data", "i.db"))
	defer ld.Close()
	if _, err := ld.Index(root); err != nil {
		t.Fatal(err)
	}
	old := byOpenedCap
	byOpenedCap = 3
	defer func() { byOpenedCap = old }()
	seen := map[string]bool{}
	for off := 0; off < 7; off += 2 {
		r, err := ld.ByOpened("txt", off, 2, false)
		if err != nil || r.Total != 7 || r.OrderedUpTo != 3 {
			t.Fatalf("offset %d: %v total %d ordered %d", off, err, r.Total, r.OrderedUpTo)
		}
		for _, h := range r.Hits {
			if seen[h.Path] {
				t.Errorf("%s twice", h.Path)
			}
			seen[h.Path] = true
		}
	}
	if len(seen) != 7 {
		t.Errorf("got %d of 7 matches", len(seen))
	}
}
