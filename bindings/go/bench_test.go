package ztk

import "testing"

// The cost of one call of each kind, from Go through the C ABI.
func benchApp(b *testing.B) *App {
	u, err := New(Options{Headless: true})
	if err != nil {
		b.Fatal(err)
	}
	b.Cleanup(u.Close)
	return u
}

func BenchmarkEval(b *testing.B) {
	u := benchApp(b)
	for i := 0; i < b.N; i++ {
		u.Eval("set", "x", "1")
	}
}

func BenchmarkEntryGet(b *testing.B) {
	u := benchApp(b)
	e, _ := u.TtkEntry(u.Root(), TtkEntryOptions{})
	e.EntryInsert("end", "hello")
	for i := 0; i < b.N; i++ {
		e.EntryGet()
	}
}

func BenchmarkSet(b *testing.B) {
	u := benchApp(b)
	l, _ := u.Label(u.Root(), LabelOptions{})
	o := LabelOptions{Text: Ptr("hi"), Width: Ptr(10)}
	for i := 0; i < b.N; i++ {
		l.Set(o)
	}
}

func BenchmarkGetText(b *testing.B) {
	u := benchApp(b)
	l, _ := u.Label(u.Root(), LabelOptions{Text: Ptr("hi")})
	for i := 0; i < b.N; i++ {
		l.GetText()
	}
}

func BenchmarkCreateDestroy(b *testing.B) {
	u := benchApp(b)
	for i := 0; i < b.N; i++ {
		l, _ := u.Label(u.Root(), LabelOptions{Text: Ptr("hi")})
		l.Destroy()
	}
}

func BenchmarkVarSetGet(b *testing.B) {
	u := benchApp(b)
	v, _ := NewVar(u, "a")
	for i := 0; i < b.N; i++ {
		v.Set("b")
		v.Get()
	}
}
