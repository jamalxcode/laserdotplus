package core

// Searching this Mac's index and the drives': matching, ranking, hits.

import (
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"time"

	"github.com/jamalxcode/laserdotplus/internal/crash"
	"github.com/jamalxcode/laserdotplus/internal/fold"

	"github.com/RoaringBitmap/roaring/v2"

	"github.com/jamalxcode/laserdotplus/internal/index"
	"github.com/jamalxcode/laserdotplus/internal/query"
)

// Search runs query against the indexes (this Mac's and the drives').
func (ld *Laserdot) Search(q string, opts SearchOptions) (*SearchResults, error) {
	r, err := ld.search(q, opts)
	if err == nil && r != nil {
		ld.dropMissing(r)
		ld.noteDemand(q, r)
	}
	return r, err
}

// dropMissing leaves out results whose file is gone (deleted while the
// change was missed, say) and has their folders listed again in the
// background, so the index forgets them too. Only this Mac's results are
// checked (a drive could be a slow network volume); a file macOS will not
// let Laserdot see is kept.
func (ld *Laserdot) dropMissing(r *SearchResults) {
	var missing []int
	for i, h := range r.Hits {
		if h.Volume == nil {
			if _, err := os.Lstat(h.Path); errors.Is(err, fs.ErrNotExist) {
				missing = append(missing, i)
			}
		}
	}
	if len(missing) == 0 {
		return
	}
	// An indexed folder that is itself missing is offline (its entries stay
	// searchable for 30 days, §10.3): only files whose indexed folder is
	// still there count as deleted.
	roots, _ := ld.db.Roots()
	rootOf := func(p string) string {
		best := ""
		for _, rt := range roots {
			if within(p, rt.Path) && len(rt.Path) > len(best) {
				best = rt.Path
			}
		}
		return best
	}
	drop := map[int]bool{}
	var gone []string
	for _, i := range missing {
		p := r.Hits[i].Path
		if root := rootOf(p); root != "" {
			if _, err := os.Stat(root); err == nil {
				drop[i] = true
				gone = append(gone, p)
			}
		}
	}
	if len(gone) == 0 {
		return
	}
	kept := r.Hits[:0]
	for i, h := range r.Hits {
		if !drop[i] {
			kept = append(kept, h)
		}
	}
	r.Hits = kept
	r.Total -= min(r.Total, uint64(len(gone)))
	var changes []Change
	for _, p := range gone {
		dir := filepath.Dir(p)
		if _, busy := ld.fixing.LoadOrStore(dir, true); !busy {
			changes = append(changes, Change{Path: dir})
		}
	}
	if len(changes) == 0 {
		return
	}
	ld.background.Add(1)
	go func() {
		defer ld.background.Done()
		defer crash.Guard("removing deleted files")
		_, _ = ld.ApplyChanges(changes)
		for _, c := range changes {
			ld.fixing.Delete(c.Path)
		}
	}()
}

func (ld *Laserdot) search(q string, opts SearchOptions) (*SearchResults, error) {
	ld.mu.RLock()
	defer ld.mu.RUnlock()
	if len(ld.drives) == 0 {
		r, _, err := searchStoreKeyed(ld.store, q, opts)
		return r, err
	}
	// This Mac's index and every attached drive's, merged into one ranking.
	t := time.Now()
	want := opts.Page.Offset + opts.Page.Limit
	sub := opts
	sub.Page.Offset, sub.Page.Limit = 0, want
	type keyed struct {
		key index.RankKey
		src int
		hit Hit
	}
	var merged []keyed
	out := &SearchResults{Hits: []Hit{}, Warnings: []query.Warning{}}
	var firstErr error
	ok := false
	for n := 0; n <= len(ld.drives); n++ {
		s := ld.store
		var volume *string
		if n > 0 {
			d := ld.drives[n-1]
			s, volume = d.store, &d.name
		}
		r, keys, err := searchStoreKeyed(s, q, sub)
		if err != nil {
			// e.g. an in: folder only one index has
			if firstErr == nil {
				firstErr = err
			}
			continue
		}
		ok = true
		out.Total += r.Total
		out.TypoFallback = out.TypoFallback || r.TypoFallback
		if len(out.Warnings) == 0 {
			out.Warnings = r.Warnings
		}
		for i, h := range r.Hits {
			h.Volume = volume
			merged = append(merged, keyed{keys[i], n, h})
		}
	}
	if !ok {
		return nil, firstErr
	}
	slices.SortStableFunc(merged, func(a, b keyed) int {
		switch {
		case a.key.Less(b.key):
			return -1
		case b.key.Less(a.key):
			return 1
		}
		return a.src - b.src
	})
	for i := opts.Page.Offset; i < min(len(merged), want); i++ {
		out.Hits = append(out.Hits, merged[i].hit)
	}
	out.ElapsedUS = uint64(time.Since(t).Microseconds())
	return out, nil
}

// searchStoreKeyed is a search plus each hit's sort key, for merging
// across indexes.
func searchStoreKeyed(s *index.Store, q string, opts SearchOptions) (*SearchResults, []index.RankKey, error) {
	t := time.Now()
	pq, err := query.Parse(q)
	if err != nil {
		return nil, nil, err
	}
	res := &SearchResults{Hits: []Hit{}, Warnings: pq.Warnings}
	if res.Warnings == nil {
		res.Warnings = []query.Warning{}
	}
	if pq.IsEmpty() {
		res.ElapsedUS = uint64(time.Since(t).Microseconds())
		return res, nil, nil
	}
	exact, err := query.Compile(pq, false)
	if err != nil {
		return nil, nil, err
	}
	exactHits, err := s.Execute(exact)
	if err != nil {
		return nil, nil, err
	}
	ranked := s.Rank(exactHits, exact, opts.Page, 0)
	res.Total = exactHits.GetCardinality()
	typoIDs := roaring.New()
	p := opts.Page
	if opts.TypoFallback && res.Total < TypoFallbackBelow && query.HasTypoCandidates(pq) {
		typo, err := query.Compile(pq, true)
		if err != nil {
			return nil, nil, err
		}
		hits, err := s.Execute(typo)
		if err != nil {
			return nil, nil, err
		}
		extra := roaring.AndNot(hits, exactHits)
		if !extra.IsEmpty() {
			res.TypoFallback = true
			res.Total += extra.GetCardinality()
			// Exact matches fill the page first; typo matches follow.
			shown := int(exactHits.GetCardinality())
			remaining := max(p.Offset+p.Limit-shown, 0)
			tp := index.Page{Sort: p.Sort, Reverse: p.Reverse, Offset: max(p.Offset-shown, 0), Limit: min(remaining, p.Limit)}
			for _, r := range s.Rank(extra, typo, tp, typoPenalty) {
				typoIDs.Add(r.ID)
				ranked = append(ranked, r)
			}
			if len(ranked) > p.Limit {
				ranked = ranked[:p.Limit]
			}
		}
	}
	keys := make([]index.RankKey, 0, len(ranked))
	var typoQ *query.Compiled
	for _, r := range ranked {
		isTypo := typoIDs.Contains(r.ID)
		h := hitOf(s, r.ID, isTypo)
		cq := exact
		if isTypo {
			if typoQ == nil {
				typoQ, _ = query.Compile(pq, true)
			}
			if typoQ != nil {
				cq = typoQ
			}
		}
		explain(s, r.ID, cq, &h)
		res.Hits = append(res.Hits, h)
		keys = append(keys, r.Key)
	}
	res.ElapsedUS = uint64(time.Since(t).Microseconds())
	return res, keys, nil
}

// explain fills h.Match (the name's matched letters) and h.Why (the detail
// a word was found by when the name does not have it) — the window's "why
// it matched" (0.1.36).
func explain(s *index.Store, id uint32, q *query.Compiled, h *Hit) {
	folded, offsets := fold.Offsets(h.Name)
	var ranges [][2]int
	for _, c := range q.Clauses {
		for _, t := range c.Terms {
			if t.Negated || t.Kind != query.CName || t.Name.OnPath {
				continue
			}
			r := t.Name.Ranges(folded)
			ranges = append(ranges, r...)
			if len(r) == 0 && t.Name.Tags && h.Why == nil {
				if field, value, ok := s.TagMatch(id, t.Name); ok {
					h.Why = &Why{Field: field, Value: value}
				}
			}
		}
	}
	h.Match = fold.RuneRanges(ranges, offsets)
}

func hitOf(s *index.Store, id uint32, typo bool) Hit {
	h := Hit{
		Path: s.Path(id), Name: s.Name(id), Kind: s.Kind(id).String(), IsDir: s.IsDir(id),
		Size: s.Size(id), Modified: s.Modified(id), Created: s.Created(id), Typo: typo,
		Media: s.MediaSummary(id),
	}
	if w, ht, ok := s.Dimensions(id); ok {
		h.Width, h.Height = &w, &ht
	}
	return h
}
