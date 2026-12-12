package core

// Help around the search box (0.1.36, the owner chose "do 1 2 4 5 6 9
// 10"): what to drop when nothing matches, a search for files like one,
// two places compared, and suggestions while typing.

import (
	"fmt"
	"math"
	"slices"
	"sort"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/RoaringBitmap/roaring/v2"

	"github.com/jamalxcode/laserdotplus/internal/fold"
	"github.com/jamalxcode/laserdotplus/internal/index"
	"github.com/jamalxcode/laserdotplus/internal/media"
	"github.com/jamalxcode/laserdotplus/internal/query"
)

// Relax is one way out of a search that found nothing: the part of the
// query to take away, the query without it, and how many files that finds.
type Relax struct {
	Removed string `json:"removed"`
	Query   string `json:"query"`
	Count   uint64 `json:"count"`
}

// MaxRelax suggestions are given.
const MaxRelax = 3

// cut removes the runes [start, end) of q and tidies spaces.
func cut(q string, start, end int) string {
	r := []rune(q)
	start, end = min(start, len(r)), min(end, len(r))
	return strings.Join(strings.Fields(string(r[:start])+" "+string(r[end:])), " ")
}

func (ld *Laserdot) count(q string) uint64 {
	r, err := ld.Search(q, SearchOptions{Page: index.Page{Limit: 1}, TypoFallback: true})
	if err != nil {
		return 0
	}
	return r.Total
}

// RelaxQuery: for a query that found nothing, each part whose removal finds
// something, most results first (a filter before a word when equal). Parts
// in keep (the window's own "-kind:folder") are never offered.
func (ld *Laserdot) RelaxQuery(q string, keep []string) []Relax {
	parsed, err := query.Parse(q)
	if err != nil {
		return []Relax{}
	}
	runes := []rune(q)
	n := len(parsed.Clauses)
	if parsed.Raw != nil {
		n++
	}
	out := []Relax{}
	if n < 2 {
		return out
	}
	for _, c := range parsed.Clauses {
		if len(c.Terms) == 0 {
			continue
		}
		start, end := c.Terms[0].Span.Start, c.Terms[len(c.Terms)-1].Span.End
		removed := string(runes[start:min(end, len(runes))])
		if slices.Contains(keep, removed) {
			continue
		}
		nq := cut(q, start, end)
		if k := ld.count(nq); k > 0 {
			out = append(out, Relax{removed, nq, k})
		}
	}
	slices.SortStableFunc(out, func(a, b Relax) int {
		if a.Count != b.Count {
			if a.Count > b.Count {
				return -1
			}
			return 1
		}
		ac, bc := strings.Contains(a.Removed, ":"), strings.Contains(b.Removed, ":")
		switch {
		case ac && !bc:
			return -1
		case bc && !ac:
			return 1
		}
		return 0
	})
	if len(out) > MaxRelax {
		out = out[:MaxRelax]
	}
	return out
}

// stores: this Mac's store and every attached drive's, with the drive's
// name ("" for this Mac). Under ld.mu.
func (ld *Laserdot) stores() ([]*index.Store, []string) {
	s := []*index.Store{ld.store}
	names := []string{""}
	for _, d := range ld.drives {
		s = append(s, d.store)
		names = append(names, d.name)
	}
	return s, names
}

// Similar is a search for files like the one at path (the owner's "find
// similar"): a video or a song by its length (within 2 %, so every copy and
// version of a film, whatever its size or resolution), a photo by the day it
// was taken, anything else by type, size (half to twice) and date (a month
// either side). It is ordinary query language, put in the search box. A
// folder gives a search inside it.
func (ld *Laserdot) Similar(path string) (string, error) {
	ld.mu.RLock()
	defer ld.mu.RUnlock()
	stores, _ := ld.stores()
	for _, s := range stores {
		id, ok := s.Resolve(path)
		if !ok {
			continue
		}
		if s.IsDir(id) && s.Kind(id) != media.App {
			return "in:" + quoteValue(folderToken(path)), nil
		}
		kind := s.Kind(id)
		day := func(t int64) string { return time.Unix(t, 0).Format("2006-01-02") }
		switch kind {
		case media.Video, media.Audio:
			if m := s.MediaSummary(id); m != nil && m.DurationMS != nil && *m.DurationMS >= 1000 {
				d := float64(*m.DurationMS) / 1000
				// ±2%, at least a second either side (a 4 s clip: 3..5).
				spread := math.Max(d*0.02, 1)
				lo, hi := math.Max(d-spread, 0), d+spread
				return fmt.Sprintf("kind:%s duration:%s..%s", kind, secs(lo), secs(hi)), nil
			}
		case media.Image:
			if t, ok := s.Taken(id); ok {
				return "kind:image taken:" + day(t), nil
			}
			if m := s.Modified(id); m > 0 {
				return "kind:image modified:" + day(m), nil
			}
		}
		var parts []string
		if ext := media.Extension(s.FoldedName(id)); ext != "" {
			parts = append(parts, "ext:"+quoteValue(ext))
		} else {
			parts = append(parts, "kind:"+kind.String())
		}
		if size := s.Size(id); size > 0 {
			parts = append(parts, "fsize:"+sizeWord(size/2)+".."+sizeWord(size*2+1))
		}
		if m := s.Modified(id); m > 0 {
			t := time.Unix(m, 0)
			parts = append(parts, "modified:"+t.AddDate(0, 0, -30).Format("2006-01-02")+".."+t.AddDate(0, 0, 30).Format("2006-01-02"))
		}
		return strings.Join(parts, " "), nil
	}
	return "", fmt.Errorf("that file is not in the index")
}

// secs: whole seconds, as the duration: filter takes them.
func secs(v float64) string { return fmt.Sprintf("%d", int64(v+0.5)) }

// sizeWord: a size as the fsize: filter takes it, rounded to what reads
// well (kb under a megabyte, mb under a gigabyte, gb above).
func sizeWord(n uint64) string {
	switch {
	case n < 1_000:
		return fmt.Sprintf("%db", n)
	case n < 1_000_000:
		return fmt.Sprintf("%dkb", n/1_000)
	case n < 1_000_000_000:
		return fmt.Sprintf("%dmb", n/1_000_000)
	default:
		return fmt.Sprintf("%dgb", n/1_000_000_000)
	}
}

// Comparison is two places compared (the owner's "is this backed up?"):
// files are the same when their names (folded) and sizes are. Files holds
// one side's files for the mode asked, biggest first.
type Comparison struct {
	OnlyA uint64 `json:"only_a"`
	OnlyB uint64 `json:"only_b"`
	Both  uint64 `json:"both"`
	// Bytes: the total size of Files' side for the mode (all of them, not
	// only those listed).
	Bytes uint64 `json:"bytes"`
	Files []Hit  `json:"files"`
}

// Compare modes.
const (
	CompareOnlyA = "only_a"
	CompareOnlyB = "only_b"
	CompareBoth  = "both"
)

// Compare compares the files of place a with place b ("local" for this Mac,
// else a drive's name), limited to the files scope finds ("" for all of
// them; a place in it is ignored), listing up to limit files of mode.
func (ld *Laserdot) Compare(a, b, scope, mode string, limit int) (*Comparison, error) {
	ld.mu.RLock()
	defer ld.mu.RUnlock()
	stores, names := ld.stores()
	pick := func(place string) (*index.Store, *string, error) {
		if place == "" || place == "local" {
			return ld.store, nil, nil
		}
		f := fold.Fold(place)
		for i, n := range names {
			if i > 0 && fold.Fold(n) == f {
				name := n
				return stores[i], &name, nil
			}
		}
		return nil, nil, fmt.Errorf("%s is not plugged in", place)
	}
	sa, va, err := pick(a)
	if err != nil {
		return nil, err
	}
	sb, vb, err := pick(b)
	if err != nil {
		return nil, err
	}
	files := func(s *index.Store) (*roaring.Bitmap, error) {
		var bm *roaring.Bitmap
		if q := withoutPlace(scope); q != "" {
			var err error
			if bm, err = queryHits(s, q); err != nil {
				return nil, err
			}
		} else {
			bm = s.Files()
		}
		out := roaring.New()
		it := bm.Iterator()
		for it.HasNext() {
			id := it.Next()
			if !s.IsDir(id) {
				out.Add(id)
			}
		}
		return out, nil
	}
	fa, err := files(sa)
	if err != nil {
		return nil, err
	}
	fb, err := files(sb)
	if err != nil {
		return nil, err
	}
	type key struct {
		name string
		size uint64
	}
	keysOf := func(s *index.Store, bm *roaring.Bitmap) map[key]bool {
		m := make(map[key]bool, bm.GetCardinality())
		it := bm.Iterator()
		for it.HasNext() {
			id := it.Next()
			m[key{s.FoldedName(id), s.Size(id)}] = true
		}
		return m
	}
	ka, kb := keysOf(sa, fa), keysOf(sb, fb)
	out := &Comparison{Files: []Hit{}}
	var list []uint32
	listStore, listVol := sa, va
	if mode == CompareOnlyB {
		listStore, listVol = sb, vb
	}
	take := func(s *index.Store, id uint32) {
		list = append(list, id)
		out.Bytes += s.Size(id)
	}
	for it := fa.Iterator(); it.HasNext(); {
		id := it.Next()
		in := kb[key{sa.FoldedName(id), sa.Size(id)}]
		if in {
			out.Both++
		} else {
			out.OnlyA++
		}
		if mode == CompareOnlyA && !in || mode == CompareBoth && in {
			take(sa, id)
		}
	}
	for it := fb.Iterator(); it.HasNext(); {
		id := it.Next()
		if !ka[key{sb.FoldedName(id), sb.Size(id)}] {
			out.OnlyB++
			if mode == CompareOnlyB {
				take(sb, id)
			}
		}
	}
	{
		sort.Slice(list, func(i, j int) bool {
			si, sj := listStore.Size(list[i]), listStore.Size(list[j])
			if si != sj {
				return si > sj
			}
			return listStore.FoldedName(list[i]) < listStore.FoldedName(list[j])
		})
		for _, id := range list[:min(len(list), max(limit, 0))] {
			h := hitOf(listStore, id, false)
			h.Volume = listVol
			out.Files = append(out.Files, h)
		}
	}
	return out, nil
}

// withoutPlace: q without its volume: words (the places are compared
// whatever the window had chosen).
func withoutPlace(q string) string {
	var keep []string
	for _, t := range splitTokens(q) {
		if strings.HasPrefix(strings.ToLower(t), "volume:") {
			continue
		}
		keep = append(keep, t)
	}
	return strings.Join(keep, " ")
}

// Suggestion is one thing to put in the search box while typing: replace
// the runes [Start, End) of the query with Insert. Label is what the list
// shows, Detail the filter it is a value of, Count how many files it finds in the
// place (0 for a filter name).
type Suggestion struct {
	Label  string `json:"label"`
	Detail string `json:"detail"`
	Insert string `json:"insert"`
	Start  int    `json:"start"`
	End    int    `json:"end"`
	Count  uint64 `json:"count"`
}

// MaxSuggestions are given.
const MaxSuggestions = 8

// suggestFields: the details a plain word is offered as a filter of.
var suggestFields = []query.FilterID{
	query.FArtist, query.FAlbum, query.FTitle, query.FCamera, query.FLens, query.FGenre, query.FAuthor,
}

// Suggest (the owner's "filter suggestions while typing"): for the word
// under cursor (a rune offset) — a filter's values with how many files have
// each (res: → 4K 12, 1080p 40), filter names it begins (re → res:), and
// details that hold it (beat → artist: the beatles 30). place is the
// window's place ("" for everywhere, else its volume: word), which the
// counts are for.
func (ld *Laserdot) Suggest(q string, cursor int, place string) []Suggestion {
	runes := []rune(q)
	cursor = min(max(cursor, 0), len(runes))
	start := cursor
	for start > 0 && runes[start-1] != ' ' {
		start--
	}
	end := cursor
	for end < len(runes) && runes[end] != ' ' {
		end++
	}
	tok := string(runes[start:end])
	neg := strings.HasPrefix(tok, "-")
	tok = strings.TrimPrefix(tok, "-")
	if strings.HasPrefix(tok, `"`) || utf8.RuneCountInString(tok) < 2 && !strings.Contains(tok, ":") {
		return []Suggestion{}
	}
	sign := ""
	if neg {
		sign = "-"
	}
	ld.mu.RLock()
	defer ld.mu.RUnlock()
	stores, _ := ld.stores()
	within := make([]*roaring.Bitmap, len(stores))
	for i, s := range stores {
		if place != "" {
			if bm, err := queryHits(s, place); err == nil {
				within[i] = bm
			} else {
				within[i] = roaring.New()
			}
		} else {
			within[i] = s.Files()
		}
	}
	countOf := func(filter string) uint64 {
		var n uint64
		for i, s := range stores {
			if within[i].IsEmpty() {
				continue
			}
			if bm, err := queryHits(s, filter); err == nil {
				n += bm.AndCardinality(within[i])
			}
		}
		return n
	}
	out := []Suggestion{}
	add := func(label, detail, insert string, count uint64) {
		if len(out) < MaxSuggestions {
			out = append(out, Suggestion{label, detail, sign + insert, start, end, count})
		}
	}
	key, value, hasColon := strings.Cut(tok, ":")
	if hasColon {
		def := query.Lookup(strings.ToLower(key), query.NoScope)
		if def == nil {
			return out
		}
		v := fold.Fold(strings.Trim(value, `"`))
		switch def.Value.Kind {
		case query.VEnum, query.VBool:
			values := def.Value.Values
			if def.Value.Kind == query.VBool {
				values = []string{"true", "false"}
			}
			for _, x := range values {
				if strings.HasPrefix(x, v) && x != v {
					if n := countOf(def.Key + ":" + x); n > 0 {
						add(x, def.Key, def.Key+":"+x, n)
					}
				}
			}
		case query.VText:
			merged := map[string]uint64{}
			for i, s := range stores {
				for _, h := range s.FacetSearch([]query.FilterID{def.ID}, v, within[i], 50) {
					merged[h.Value] += h.Count
				}
			}
			for _, h := range rankFacets(merged, v) {
				if h.Value != v {
					add(displayValue(h.Value), def.Key, def.Key+":"+quoteValue(h.Value), h.Count)
				}
			}
		}
		return out
	}
	// A filter name the word begins (re → res:).
	low := strings.ToLower(tok)
	for i := range query.Filters {
		f := &query.Filters[i]
		if strings.HasPrefix(f.Key, low) && f.Key != low {
			add(f.Key+":", "", f.Key+":", 0)
			break
		}
	}
	// Details holding the word, as filters (beat → artist:"the beatles").
	if utf8.RuneCountInString(tok) >= 3 {
		folded := fold.Fold(tok)
		type fv struct{ field, value string }
		merged := map[fv]uint64{}
		for i, s := range stores {
			for _, h := range s.FacetSearch(suggestFields, folded, within[i], 50) {
				merged[fv{h.Field, h.Value}] += h.Count
			}
		}
		keys := make([]fv, 0, len(merged))
		for k := range merged {
			keys = append(keys, k)
		}
		sort.Slice(keys, func(i, j int) bool {
			pi, pj := strings.HasPrefix(keys[i].value, folded), strings.HasPrefix(keys[j].value, folded)
			if pi != pj {
				return pi
			}
			if merged[keys[i]] != merged[keys[j]] {
				return merged[keys[i]] > merged[keys[j]]
			}
			return keys[i].field+keys[i].value < keys[j].field+keys[j].value
		})
		for _, k := range keys {
			add(displayValue(k.value), k.field, k.field+":"+quoteValue(k.value), merged[k])
		}
	}
	return out
}

// rankFacets: values containing v, those starting with it first, then the
// most common.
func rankFacets(m map[string]uint64, v string) []index.FacetHit {
	out := make([]index.FacetHit, 0, len(m))
	for k, n := range m {
		out = append(out, index.FacetHit{Value: k, Count: n})
	}
	sort.Slice(out, func(i, j int) bool {
		pi, pj := strings.HasPrefix(out[i].Value, v), strings.HasPrefix(out[j].Value, v)
		if pi != pj {
			return pi
		}
		if out[i].Count != out[j].Count {
			return out[i].Count > out[j].Count
		}
		return out[i].Value < out[j].Value
	})
	return out
}
