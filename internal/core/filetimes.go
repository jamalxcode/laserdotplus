package core

import (
	"sort"
	"sync"
	"time"

	"github.com/jamalxcode/laserdotplus/internal/index"
	"github.com/jamalxcode/laserdotplus/internal/scan"
)

// FileTime: one file's dates (Unix seconds; 0 when not recorded).
type FileTime struct {
	Path     string `json:"path"`
	Created  int64  `json:"created"`
	Modified int64  `json:"modified"`
	Opened   int64  `json:"opened"`
	Added    int64  `json:"added"`
}

// MaxFileTimes: paths per request (the rows of a page of results).
const MaxFileTimes = 2000

// FileTimes reads the dates of the given files — last opened as macOS records
// it on the file — for the rows the app shows (the owner: last opened must
// show; Big & Old asks which big files were not opened for years). Read from
// the files when asked, never while indexing. A file that is gone is left out.
func (ld *Laserdot) FileTimes(paths []string) []FileTime {
	if len(paths) > MaxFileTimes {
		paths = paths[:MaxFileTimes]
	}
	out := make([]FileTime, 0, len(paths))
	read := map[int]int64{}
	for i, p := range paths {
		t, err := scan.FileTimes(p)
		if err != nil {
			continue
		}
		read[i] = t.Opened
		out = append(out, FileTime{Path: p, Created: t.Created, Modified: t.Modified, Opened: t.Opened, Added: t.Added})
	}
	// What was just read is remembered for the next last-opened sort.
	ld.rememberOpened(ld.openedPlaces(), paths, read)
	return out
}

// ByOpenedLimit: how many matches are looked at for a last-opened order (one
// small read each).
const ByOpenedLimit = 50_000

// byOpenedCap is ByOpenedLimit (tests lower it).
var byOpenedCap = ByOpenedLimit

// ByOpened: the matches of q in order of when macOS says each was last opened
// (newest first; reverse: oldest — never opened — first), over the whole
// search, not just a page (the critique: the Last Opened column sorted only
// the rows loaded). One attribute read per match, up to ByOpenedLimit.
func (ld *Laserdot) ByOpened(q string, offset, limit int, reverse bool) (*SearchResults, error) {
	// The next pages of the same list reuse the order the first page made (a
	// few minutes at most): one read of every match per list, not per page,
	// and pages that agree with each other while dates are read again.
	if offset > 0 {
		if r, ok := ld.openedOrderFor(q, reverse); ok {
			return ld.openedPage(q, r, offset, limit)
		}
	}
	r, err := ld.search(q, SearchOptions{Page: index.Page{Limit: byOpenedCap}})
	if err != nil || r == nil {
		return r, err
	}
	paths := make([]string, len(r.Hits))
	for i := range r.Hits {
		paths[i] = r.Hits[i].Path
	}
	// Remembered dates at once (on the drive for a drive); read again in the
	// background so a file opened since is right next time.
	dates, ok, fromMemory := ld.openedDatesOf(paths)
	for i := range r.Hits {
		if ok[i] {
			r.Hits[i].Opened = dates[i]
		}
	}
	if fromMemory {
		ld.refreshOpened(paths)
	}
	sort.SliceStable(r.Hits, func(i, j int) bool {
		if reverse {
			return r.Hits[i].Opened < r.Hits[j].Opened
		}
		return r.Hits[i].Opened > r.Hits[j].Opened
	})
	ld.keepOpenedOrder(q, reverse, r)
	return ld.openedPage(q, r, offset, limit)
}

// lastOpenedOrder: the last last-opened order made, for its next pages.
type lastOpenedOrder struct {
	mu      sync.Mutex
	q       string
	reverse bool
	at      time.Time
	r       *SearchResults
}

const openedOrderKept = 3 * time.Minute

func (ld *Laserdot) keepOpenedOrder(q string, reverse bool, r *SearchResults) {
	o := &ld.openedOrder
	o.mu.Lock()
	defer o.mu.Unlock()
	c := *r
	c.Hits = append([]Hit(nil), r.Hits...)
	o.q, o.reverse, o.at, o.r = q, reverse, time.Now(), &c
}

func (ld *Laserdot) openedOrderFor(q string, reverse bool) (*SearchResults, bool) {
	o := &ld.openedOrder
	o.mu.Lock()
	defer o.mu.Unlock()
	if o.r == nil || o.q != q || o.reverse != reverse || time.Since(o.at) > openedOrderKept {
		return nil, false
	}
	c := *o.r
	c.Hits = append([]Hit(nil), o.r.Hits...)
	return &c, true
}

// openedPage cuts one page out of a last-opened order (r: the ordered matches,
// r.Total the whole search's count).
func (ld *Laserdot) openedPage(q string, r *SearchResults, offset, limit int) (*SearchResults, error) {
	total := r.Total
	// Past the matches put in order, the rest follow in the search's own
	// order: every match is still there (the count is the whole search's,
	// and Select All gets them all), and OrderedUpTo says where the
	// last-opened order ends.
	limit = max(limit, 1)
	n := len(r.Hits)
	offset = max(offset, 0)
	page := []Hit{}
	if offset < n {
		page = append(page, r.Hits[offset:min(n, offset+limit)]...)
	}
	if len(page) < limit && uint64(n) < total {
		rest, err := ld.search(q, SearchOptions{Page: index.Page{Offset: max(offset, n), Limit: limit - len(page)}})
		if err == nil && rest != nil {
			page = append(page, rest.Hits...)
		}
	}
	r.Hits = page
	r.Total = total
	if uint64(n) < total {
		r.OrderedUpTo = uint64(n)
	}
	return r, nil
}
