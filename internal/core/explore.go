package core

import (
	"fmt"
	"math"
	"slices"
	"strings"
	"time"
	"unicode"

	"github.com/jamalxcode/laserdotplus/internal/fold"
	"github.com/jamalxcode/laserdotplus/internal/media"
	"github.com/jamalxcode/laserdotplus/internal/query"
)

// Exploring (0.1.38): range sliders over a bar chart of where the files
// are, what several files have in common, and Find Similar by one way.
// Everything is counted from the indexes in memory; nothing is written.

// Bin: one bar of a histogram — the files from Lo up to Hi. Lo and Hi are
// written as the field's filter takes them, so the bins from i to j are the
// search Field+":"+Bins[i].Lo+".."+Bins[j].Hi; LoText and HiText read well.
type Bin struct {
	Lo     string `json:"lo"`
	Hi     string `json:"hi"`
	LoText string `json:"lo_text"`
	HiText string `json:"hi_text"`
	Count  uint64 `json:"count"`
}

// Histogram: how the files a search finds spread over one measure.
type Histogram struct {
	Field string `json:"field"`
	Bins  []Bin  `json:"bins"`
	Total uint64 `json:"total"`
}

// HistogramFields: the measures with a range slider, as the filter names them.
var HistogramFields = []string{"fsize", "duration", "modified", "height"}

// Histogram spreads the files q finds over field (fsize, duration,
// modified, height). The edges are round numbers (1, 2, 5 MB…; 1, 5, 10
// minutes…; months or years; 480p, 720p…) spanning the files found.
func (ld *Laserdot) Histogram(q, field string) (*Histogram, error) {
	if !slices.Contains(HistogramFields, field) {
		return nil, fmt.Errorf("no range for %q", field)
	}
	if strings.TrimSpace(q) == "" {
		q = "-kind:folder" // nothing typed: every file
	}
	ld.mu.RLock()
	defer ld.mu.RUnlock()
	var vals []int64
	for _, p := range ld.placesFor("") {
		hits, err := queryHits(p.s, q)
		if err != nil {
			return nil, err
		}
		hits = filesOnly(p.s, hits)
		for it := hits.Iterator(); it.HasNext(); {
			id := it.Next()
			switch field {
			case "fsize":
				vals = append(vals, int64(p.s.Size(id)))
			case "duration":
				if ms := p.s.DurationMS(id); ms >= 1000 {
					vals = append(vals, int64(ms/1000))
				}
			case "modified":
				if m := p.s.Modified(id); m > 0 {
					vals = append(vals, m)
				}
			case "height":
				if _, h, ok := p.s.Dimensions(id); ok && h > 0 {
					vals = append(vals, int64(h))
				}
			}
		}
	}
	out := &Histogram{Field: field, Bins: []Bin{}, Total: uint64(len(vals))}
	if len(vals) == 0 {
		return out, nil
	}
	lo, hi := slices.Min(vals), slices.Max(vals)
	var edges []int64
	var tok, text func(int64) string
	switch field {
	case "fsize":
		edges = spanEdges(niceSizes(), lo, hi)
		tok = func(v int64) string { return sizeWord(uint64(v)) }
		text = func(v int64) string { return sizeText(uint64(v)) }
	case "duration":
		edges = spanEdges([]int64{0, 5, 10, 20, 30, 60, 120, 300, 600, 1200, 1800, 2700, 3600, 5400, 7200, 10800, 14400, 21600, 43200, 86400}, lo, hi)
		tok = func(v int64) string { return fmt.Sprint(v) }
		text = durationText
	case "height":
		edges = spanEdges([]int64{0, 240, 360, 480, 576, 720, 1080, 1440, 2160, 4320, 8640, 17280}, lo, hi)
		tok = func(v int64) string { return fmt.Sprint(v) }
		text = heightText
	case "modified":
		edges, tok, text = dateEdges(lo, hi)
	}
	// Files close together fall in one or two round bars: even steps instead
	// (exact bytes for sizes), so there is something to slide over.
	exact := field != "fsize" // whole numbers and days: a bar's Hi is inclusive
	if len(edges) < 5 && hi > lo && field != "modified" {
		step := (hi + 1 - lo + 7) / 8
		edges = nil
		for e := lo; e <= hi; e += step {
			edges = append(edges, e)
		}
		edges = append(edges, edges[len(edges)-1]+step)
		if field == "fsize" {
			tok, exact = func(v int64) string { return fmt.Sprintf("%db", v) }, true
		}
	}
	counts := make([]uint64, len(edges)-1)
	for _, v := range vals {
		// The bin whose [edge, next edge) holds v.
		i, _ := slices.BinarySearch(edges, v+1)
		i = min(max(i-1, 0), len(counts)-1)
		counts[i]++
	}
	for i := range counts {
		hiTok := tok(edges[i+1])
		if exact {
			hiTok = tok(edges[i+1] - 1)
		}
		out.Bins = append(out.Bins, Bin{Lo: tok(edges[i]), Hi: hiTok, LoText: text(edges[i]), HiText: text(edges[i+1]), Count: counts[i]})
	}
	return out, nil
}

// spanEdges: the edges of nice from the last one at or below lo to the first
// one above hi (one past the end when hi is beyond them all).
func spanEdges(nice []int64, lo, hi int64) []int64 {
	a, b := 0, len(nice)-1
	for a+1 < len(nice) && nice[a+1] <= lo {
		a++
	}
	for b > a+1 && nice[b-1] > hi {
		b--
	}
	out := slices.Clone(nice[a : b+1])
	if out[len(out)-1] <= hi {
		out = append(out, hi+1)
	}
	if len(out) < 2 {
		out = append(out, out[0]+1)
	}
	return out
}

// niceSizes: 0, then 1, 2, 5 × 10ⁿ bytes from 1 KB to 50 TB.
func niceSizes() []int64 {
	out := []int64{0}
	for p := int64(1_000); p <= 10_000_000_000_000; p *= 10 {
		out = append(out, p, 2*p, 5*p)
	}
	return out
}

// dateEdges: days for up to two months, months for up to three years, else years (five-year steps
// beyond forty), as dates the modified: filter takes.
func dateEdges(lo, hi int64) ([]int64, func(int64) string, func(int64) string) {
	a, b := time.Unix(lo, 0).Local(), time.Unix(hi, 0).Local()
	var edges []int64
	day := func(v int64) string { return time.Unix(v, 0).Local().Format("2006-01-02") }
	if b.Sub(a) <= 62*24*time.Hour {
		// Two months or less: days.
		for t := time.Date(a.Year(), a.Month(), a.Day(), 0, 0, 0, 0, time.Local); !t.After(b); t = t.AddDate(0, 0, 1) {
			edges = append(edges, t.Unix())
		}
		last := time.Unix(edges[len(edges)-1], 0).Local().AddDate(0, 0, 1)
		edges = append(edges, last.Unix())
		return edges, day, func(v int64) string { return time.Unix(v, 0).Local().Format("2 Jan") }
	}
	if b.Sub(a) <= 3*366*24*time.Hour {
		for t := time.Date(a.Year(), a.Month(), 1, 0, 0, 0, 0, time.Local); !t.After(b); t = t.AddDate(0, 1, 0) {
			edges = append(edges, t.Unix())
		}
		last := time.Unix(edges[len(edges)-1], 0).Local().AddDate(0, 1, 0)
		edges = append(edges, last.Unix())
		return edges, day, func(v int64) string { return time.Unix(v, 0).Local().Format("Jan 2006") }
	}
	step := 1
	if b.Year()-a.Year() > 40 {
		step = 5
	}
	y := a.Year() - a.Year()%step
	for ; y <= b.Year(); y += step {
		edges = append(edges, time.Date(y, 1, 1, 0, 0, 0, 0, time.Local).Unix())
	}
	edges = append(edges, time.Date(y, 1, 1, 0, 0, 0, 0, time.Local).Unix())
	return edges, day, func(v int64) string { return time.Unix(v, 0).Local().Format("2006") }
}

// sizeText: "200 MB" (decimal units, as Finder).
func sizeText(n uint64) string {
	switch {
	case n < 1_000:
		return fmt.Sprintf("%d bytes", n)
	case n < 1_000_000:
		return fmt.Sprintf("%d KB", n/1_000)
	case n < 1_000_000_000:
		return fmt.Sprintf("%d MB", n/1_000_000)
	case n < 1_000_000_000_000:
		return fmt.Sprintf("%d GB", n/1_000_000_000)
	default:
		return fmt.Sprintf("%d TB", n/1_000_000_000_000)
	}
}

// durationText: "40 s", "5 min", "1 h 30 min".
func durationText(s int64) string {
	switch {
	case s < 60:
		return fmt.Sprintf("%d s", s)
	case s < 3600:
		return fmt.Sprintf("%d min", s/60)
	case s%3600 == 0:
		return fmt.Sprintf("%d h", s/3600)
	default:
		return fmt.Sprintf("%d h %d min", s/3600, s%3600/60)
	}
}

// heightText: "720p", "4K".
func heightText(h int64) string {
	switch {
	case h >= 8640:
		return "16K"
	case h >= 4320:
		return "8K"
	case h >= 2160:
		return "4K"
	default:
		return fmt.Sprintf("%dp", h)
	}
}

// Shared: one thing several files have in common, as a search word.
type Shared struct {
	Field string `json:"field"` // kind, ext, folder, res, camera, year…
	Value string `json:"value"` // how it reads
	Token string `json:"token"`
}

// sharedFacets: the text details compared, in the order they are listed.
var sharedFacets = []query.FilterID{query.FCamera, query.FLens, query.FArtist, query.FAlbum, query.FGenre,
	query.FAuthor, query.FCodec, query.FAcodec, query.FSoftware}

// Common: what every file at paths shares — kind, type, folder, resolution,
// camera, lens, artist, album, genre, author, codecs, the day/month/year it
// was taken or changed, about the same length or size, the same place —
// each as a search word, the most telling first. Unknown paths are skipped.
func (ld *Laserdot) Common(paths []string) ([]Shared, error) {
	ld.mu.RLock()
	defer ld.mu.RUnlock()
	type file struct {
		p  placed
		id uint32
	}
	var fs []file
	for _, path := range paths {
		if p, id, ok := ld.locate(path); ok && !p.s.IsDir(id) {
			fs = append(fs, file{p, id})
		}
	}
	if len(fs) < 2 {
		return nil, fmt.Errorf("choose two files or more")
	}
	out := []Shared{}
	// same: the value every file has, if they all have the same one.
	same := func(of func(f file) string) (string, bool) {
		v := of(fs[0])
		if v == "" {
			return "", false
		}
		for _, f := range fs[1:] {
			if of(f) != v {
				return "", false
			}
		}
		return v, true
	}
	if v, ok := same(func(f file) string { return f.p.s.Kind(f.id).String() }); ok {
		out = append(out, Shared{"kind", v, "kind:" + v})
	}
	if v, ok := same(func(f file) string { return media.Extension(f.p.s.FoldedName(f.id)) }); ok {
		out = append(out, Shared{"ext", v, "ext:" + quoteValue(v)})
	}
	if v, ok := same(func(f file) string { return f.p.s.Path(f.p.s.Parent(f.id)) }); ok {
		out = append(out, Shared{"folder", v, "in:" + quoteValue(folderToken(v))})
	}
	if v, ok := same(func(f file) string {
		if w, h, ok := f.p.s.Dimensions(f.id); ok && f.p.s.Kind(f.id) == media.Video {
			return resClass(w, h)
		}
		return ""
	}); ok {
		out = append(out, Shared{"res", v, "res:" + v})
	}
	for _, fid := range sharedFacets {
		if v, ok := same(func(f file) string { return f.p.s.FacetOf(f.id, fid) }); ok {
			key := query.ByID(fid).Key
			out = append(out, Shared{key, v, key + ":" + quoteValue(v)})
		}
	}
	// When: the day, else month, else year all were taken (photos) or changed.
	when := func(field string, at func(f file) (int64, bool)) bool {
		// Said "14/12/26", "Dec 2026", "2026"; searched as 2026-12-14 (0.1.41).
		shown := map[string]string{"2006-01-02": "02/01/06", "2006-01": "Jan 2006", "2006": "2006"}
		for _, layout := range []string{"2006-01-02", "2006-01", "2006"} {
			var first int64
			if v, ok := same(func(f file) string {
				if t, ok := at(f); ok {
					first = t
					return time.Unix(t, 0).Local().Format(layout)
				}
				return ""
			}); ok {
				out = append(out, Shared{field, time.Unix(first, 0).Local().Format(shown[layout]), field + ":" + v})
				return true
			}
		}
		return false
	}
	if !when("taken", func(f file) (int64, bool) { return f.p.s.Taken(f.id) }) {
		when("modified", func(f file) (int64, bool) { m := f.p.s.Modified(f.id); return m, m > 0 })
	}
	// About the same length (within 10 %) or size (within half to twice).
	durs := make([]float64, 0, len(fs))
	sizes := make([]uint64, 0, len(fs))
	for _, f := range fs {
		if ms := f.p.s.DurationMS(f.id); ms >= 1000 {
			durs = append(durs, float64(ms)/1000)
		}
		sizes = append(sizes, f.p.s.Size(f.id))
	}
	if len(durs) == len(fs) {
		a, b := slices.Min(durs), slices.Max(durs)
		if b <= a*1.1+1 {
			lo, hi := math.Max(a-math.Max(a*0.02, 1), 0), b+math.Max(b*0.02, 1)
			out = append(out, Shared{"duration", durationText(int64(a+0.5)) + "–" + durationText(int64(b+0.5)),
				"duration:" + secs(lo) + ".." + secs(hi)})
		}
	}
	if a, b := slices.Min(sizes), slices.Max(sizes); a > 0 && b <= a*2 {
		out = append(out, Shared{"fsize", sizeText(a) + "–" + sizeText(b), "fsize:" + sizeToken(a*4/5) + ".." + sizeToken(b*5/4+1)})
	}
	// The same place: every position within about a kilometre.
	var lats, lons []float64
	for _, f := range fs {
		if la, lo, ok := f.p.s.Position(f.id); ok {
			lats, lons = append(lats, la), append(lons, lo)
		}
	}
	if len(lats) == len(fs) {
		la0, la1, lo0, lo1 := slices.Min(lats), slices.Max(lats), slices.Min(lons), slices.Max(lons)
		if la1-la0 < 0.01 && lo1-lo0 < 0.013 {
			out = append(out, Shared{"place", fmt.Sprintf("%.3f, %.3f", (la0+la1)/2, (lo0+lo1)/2),
				fmt.Sprintf("lat:%.4f..%.4f lon:%.4f..%.4f", la0-0.003, la1+0.003, lo0-0.004, lo1+0.004)})
		}
	}
	return out, nil
}

// sizeToken: a size for fsize: with four significant figures or more (bytes
// under 10 KB, KB under 10 MB, MB under 10 GB, GB above), so a range of
// ±10 % stays one.
func sizeToken(n uint64) string {
	switch {
	case n < 10_000:
		return fmt.Sprintf("%db", n)
	case n < 10_000_000:
		return fmt.Sprintf("%dkb", n/1_000)
	case n < 10_000_000_000:
		return fmt.Sprintf("%dmb", n/1_000_000)
	default:
		return fmt.Sprintf("%dgb", n/1_000_000_000)
	}
}

// SimilarWays: the ways Find Similar can compare (the owner chose "Similar
// by…"): look (pictures; Looks Like This), place, shoot, length, size, name,
// type ("" or type is the one-guess Similar).
var SimilarWays = []string{"look", "place", "shoot", "length", "size", "name", "type"}

// SimilarBy is a search for files like the one at path in one way. It fails
// with a reason when the file does not say (no place, no length…). "look"
// is answered by LooksLike, not here.
func (ld *Laserdot) SimilarBy(path, by string) (string, error) {
	if by == "" || by == "type" {
		return ld.Similar(path)
	}
	ld.mu.RLock()
	defer ld.mu.RUnlock()
	p, id, ok := ld.locate(path)
	if !ok {
		return "", fmt.Errorf("that file is not in the index")
	}
	s := p.s
	kind := s.Kind(id)
	switch by {
	case "place":
		la, lo, ok := s.Position(id)
		if !ok {
			return "", fmt.Errorf("it does not say where it was taken")
		}
		return fmt.Sprintf("lat:%.4f..%.4f lon:%.4f..%.4f", la-0.003, la+0.003, lo-0.004, lo+0.004), nil
	case "shoot":
		t, ok := s.Taken(id)
		if !ok {
			return "", fmt.Errorf("it does not say when it was taken")
		}
		q := "taken:" + time.Unix(t, 0).Local().Format("2006-01-02")
		if c := s.FacetOf(id, query.FCamera); c != "" {
			q = "camera:" + quoteValue(c) + " " + q
		}
		return q, nil
	case "length":
		ms := s.DurationMS(id)
		if ms < 1000 {
			return "", fmt.Errorf("it has no length")
		}
		d := float64(ms) / 1000
		spread := math.Max(d*0.02, 1)
		return fmt.Sprintf("duration:%s..%s", secs(math.Max(d-spread, 0)), secs(d+spread)), nil
	case "size":
		n := s.Size(id)
		if n == 0 || s.IsDir(id) {
			return "", fmt.Errorf("it is empty")
		}
		return "kind:" + kind.String() + " fsize:" + sizeToken(n*9/10) + ".." + sizeToken(n*11/10+1), nil
	case "name":
		words := nameFamily(s.Name(id))
		if len(words) == 0 {
			return "", fmt.Errorf("its name has no words to go by")
		}
		return strings.Join(words, " "), nil
	case "look":
		return "", fmt.Errorf("looks are compared by Looks Like This")
	}
	return "", fmt.Errorf("no way %q", by)
}

// familyNoise: words that mark a version or a copy, not a name.
var familyNoise = map[string]bool{"copy": true, "final": true, "edit": true, "edited": true, "new": true, "old": true,
	"version": true, "draft": true, "export": true, "backup": true, "the": true, "and": true}

// nameFamily: the words that make a name, without its extension, small
// numbers ("(1)", "0001"), versions ("v2") and words such as copy or final —
// so "holiday 2019", "holiday_2019 (1)" and "Holiday 2019 final" are one
// family, and IMG_0001 belongs with IMG_0002. Years stay.
func nameFamily(name string) []string {
	if i := strings.LastIndexByte(name, '.'); i > 0 {
		name = name[:i]
	}
	parts := strings.FieldsFunc(fold.Fold(name), func(r rune) bool { return !unicode.IsLetter(r) && !unicode.IsDigit(r) })
	var out []string
	for _, w := range parts {
		digits := strings.IndexFunc(w, func(r rune) bool { return !unicode.IsDigit(r) }) < 0
		switch {
		case digits && !(len(w) == 4 && (w[:2] == "19" || w[:2] == "20")), // numbers, but years
			len(w) < 2,
			familyNoise[w],
			len(w) <= 3 && w[0] == 'v' && strings.IndexFunc(w[1:], func(r rune) bool { return !unicode.IsDigit(r) }) < 0:
			continue
		}
		if !slices.Contains(out, w) {
			out = append(out, w)
		}
	}
	return out
}
