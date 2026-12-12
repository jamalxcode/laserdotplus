package query

import "testing"

func TestSizeAndLengthInWords(t *testing.T) {
	for _, c := range []struct {
		in   string
		want string
		n    int
	}{
		{"over 1gb", "fsize:>1000000000", 2},
		{"over 1 gb", "fsize:>1000000000", 3},
		{"bigger than 500 mb", "fsize:>500000000", 4},
		{"larger than 1.5gb", "fsize:>1500000000", 3},
		{"under 10mb", "fsize:<10000000", 2},
		{"smaller than 2 kb", "fsize:<2000", 4},
		{"at least 4 gb", "fsize:>=4000000000", 4},
		{"at most 1 tb", "fsize:<=1000000000000", 4},
		{"longer than 2 hours", "duration:>7200", 4},
		{"longer than an hour", "duration:>3600", 4},
		{"shorter than 10 seconds", "duration:<10", 4},
		{"under 3 min", "duration:<180", 3},
		{"over 90 minutes", "duration:>5400", 3},
		{"more than 2 hours", "duration:>7200", 4},
		{"game over 2", "", 0},
		{"over 2", "", 0},
		{"longer than 2 gb", "", 0},
		{"bigger than an hour", "", 0},
		{"least 4 gb", "", 0},
		{"at 4 gb", "", 0},
		{"over the rainbow", "", 0},
	} {
		got, n := amountPhrase(splitWords(c.in))
		if got != c.want || n != c.n {
			t.Errorf("%q: got %q/%d, want %q/%d", c.in, got, n, c.want, c.n)
		}
	}
	// In a query: the words become a filter, the rest stay words.
	q, err := Parse("trip over 1 gb vertical")
	if err != nil {
		t.Fatal(err)
	}
	if len(q.Clauses) != 3 || q.Clauses[1].Terms[0].Filter.Def.Key != "fsize" ||
		q.Clauses[2].Terms[0].Filter.Def.Key != "orientation" {
		t.Errorf("parsed %+v", q.Clauses)
	}
}
