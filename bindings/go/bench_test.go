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

// Set and EntryInsert in a Batch of 100 calls: one call into C for each
// 100. The time is for one call.
func BenchmarkBatchSet(b *testing.B) {
	u := benchApp(b)
	l, _ := u.Label(u.Root(), LabelOptions{})
	o := LabelOptions{Text: Ptr("hi"), Width: Ptr(10)}
	b.ResetTimer()
	for i := 0; i < b.N; i += 100 {
		u.Batch(func() {
			for j := 0; j < 100; j++ {
				l.Set(o)
			}
		})
	}
}

func BenchmarkBatchIcursor(b *testing.B) {
	u := benchApp(b)
	e, _ := u.TtkEntry(u.Root(), TtkEntryOptions{})
	e.EntryInsert("end", "hello")
	b.ResetTimer()
	for i := 0; i < b.N; i += 100 {
		u.Batch(func() {
			for j := 0; j < 100; j++ {
				e.EntrySetCursor("2")
			}
		})
	}
}

func BenchmarkIcursor(b *testing.B) {
	u := benchApp(b)
	e, _ := u.TtkEntry(u.Root(), TtkEntryOptions{})
	e.EntryInsert("end", "hello")
	for i := 0; i < b.N; i++ {
		e.EntrySetCursor("2")
	}
}

// The calls with a typed path in libztk (src/abi_fast.zig).
func BenchmarkPack(b *testing.B) {
	u := benchApp(b)
	f, _ := u.Frame(u.Root(), FrameOptions{})
	two := 2
	for i := 0; i < b.N; i++ {
		f.Pack(Pack{Side: SideLeft, Padx: &two})
	}
}

func BenchmarkGrid(b *testing.B) {
	u := benchApp(b)
	f, _ := u.Frame(u.Root(), FrameOptions{})
	one, two, sticky := 1, 2, "nsew"
	for i := 0; i < b.N; i++ {
		f.Grid(Grid{Row: &one, Column: &two, Sticky: &sticky, Padx: &two})
	}
}

func benchCanvas(b *testing.B) Canvas {
	u := benchApp(b)
	c, _ := u.Canvas(u.Root(), CanvasOptions{})
	if _, err := u.Eval(c.Path, "create", "rectangle", "10", "10", "20", "20"); err != nil {
		b.Fatal(err)
	}
	return c
}

func BenchmarkCanvasMove(b *testing.B) {
	c := benchCanvas(b)
	for i := 0; i < b.N; i++ {
		c.CanvasMove("1", 1, 0)
	}
}

func BenchmarkCanvasCoords(b *testing.B) {
	c := benchCanvas(b)
	for i := 0; i < b.N; i++ {
		c.CanvasCoords("1", "10 10 20 20")
	}
}

func BenchmarkCanvasItemconfigure(b *testing.B) {
	c := benchCanvas(b)
	colors := [2]string{"red", "blue"}
	for i := 0; i < b.N; i++ {
		c.CanvasSetItem("1", "-fill", colors[i&1])
	}
}

// CanvasMove in a Prepared of 100 calls, run again with a new dx each
// time, and 50 pairs of EntryIcursor and EntryGet in a Prepared: one
// call into C for each 100 calls. The time is for one call.
func BenchmarkPreparedMove(b *testing.B) {
	c := benchCanvas(b)
	p, _ := c.ui.Prepare(func() {
		for j := 0; j < 100; j++ {
			c.CanvasMove("1", 1, 0)
		}
	})
	defer p.Close()
	b.ResetTimer()
	for i := 0; i < b.N; i += 100 {
		p.SetInt(0, 2, i&1)
		p.Run()
	}
}

func BenchmarkPreparedEntryGet(b *testing.B) {
	u := benchApp(b)
	e, _ := u.TtkEntry(u.Root(), TtkEntryOptions{})
	e.EntryInsert("end", "hello")
	p, _ := u.Prepare(func() {
		for j := 0; j < 50; j++ {
			e.EntrySetCursor("2")
			e.EntryGet()
		}
	})
	defer p.Close()
	b.ResetTimer()
	for i := 0; i < b.N; i += 100 {
		p.Run()
		_ = p.String(49)
	}
}

// The same 50 pairs in a Batch: each get runs the calls before it and
// crosses on its own.
func BenchmarkBatchEntryGet(b *testing.B) {
	u := benchApp(b)
	e, _ := u.TtkEntry(u.Root(), TtkEntryOptions{})
	e.EntryInsert("end", "hello")
	b.ResetTimer()
	for i := 0; i < b.N; i += 100 {
		u.Batch(func() {
			for j := 0; j < 50; j++ {
				e.EntrySetCursor("2")
				e.EntryGet()
			}
		})
	}
}
