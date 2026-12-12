// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause

package ztk

/*
#include <stdlib.h>
#include <stdint.h>
#include "ztk.h"
// The address of a text in a slot is an integer: C makes it a pointer,
// so that Go does not convert an integer to a pointer.
static const char *ztk_go_text(uintptr_t p) { return (const char *)p; }
*/
import "C"

import (
	"errors"
	"math"
	"strconv"
	"unsafe"
)

// batch is the list of the calls of a Batch, in C memory: for each call
// its op (batch_gen.go) and its arguments, one 64-bit word each, as
// ztk_batch takes them.
type batch struct {
	buf *C.uint64_t
	n   int // words in the list
	cap int // words of buf
}

// batchFlush is the length of a list that runs before more calls go in.
const batchFlush = 4096

// Batch runs f, and runs the calls of f that give no result, such as
// Set, Pack, or Insert, together in one call into C at its end, in their
// order. A call of f that gives a result, such as GetText, first runs
// the calls before it, so it sees their changes. Each call into C from
// Go has a fixed cost, so a batch of many small calls is faster.
//
// A call in the list gives no error when f makes it: Batch gives the
// first error. After it the calls of the list that follow do not run,
// as a Tcl script stops at its first error, and each call of f gives
// the error. A Batch in f is part of the outer one. A callback that runs
// in the batch makes its calls at once.
func (u *App) Batch(f func()) error {
	if u.bat != nil {
		f()
		return u.batErr
	}
	m := u.sc.mark()
	u.sc.hold++
	u.bat = &u.batch
	defer func() {
		u.bat = nil
		u.batErr = nil
		u.sc.hold--
		u.sc.pop(m)
	}()
	f()
	u.flush()
	return u.batErr
}

// queue puts a call in the list of the Batch.
func (u *App) queue(op uint64, args ...uint64) error {
	if u.batErr != nil {
		return u.batErr
	}
	b := u.bat
	if u.prep != nil {
		u.prep.calls = append(u.prep.calls, b.n)
	}
	if b.n+1+len(args) > b.cap {
		c := max(2*b.cap, 256, b.n+1+len(args))
		b.buf = (*C.uint64_t)(C.realloc(unsafe.Pointer(b.buf), C.size_t(c*8)))
		b.cap = c
	}
	l := unsafe.Slice((*uint64)(unsafe.Pointer(b.buf)), b.cap)
	l[b.n] = op
	copy(l[b.n+1:], args)
	b.n += 1 + len(args)
	if b.n >= batchFlush && u.prep == nil {
		u.flush()
	}
	return nil
}

// flush runs the list of the Batch in one call into C. A callback of
// the calls runs its own calls at once, so the batch is off while the
// list runs. The list of a Prepare does not run: Run runs it.
func (u *App) flush() {
	b := u.bat
	if b == nil || b.n == 0 || u.prep != nil {
		return
	}
	n := b.n
	b.n = 0
	u.bat = nil
	var done C.size_t
	rc := C.ztk_batch(u.abi(), b.buf, C.size_t(n), &done)
	u.bat = b
	if rc != 0 && u.batErr == nil {
		u.batErr = u.check(rc)
	}
}

// release frees the list of the Batch.
func (b *batch) release() {
	C.free(unsafe.Pointer(b.buf))
	b.buf, b.n, b.cap = nil, 0, 0
}

// floatWord gives the bits of f, an argument of a call in a batch.
func floatWord(f float64) uint64 { return math.Float64bits(f) }

// boolWord gives b as an argument of a call in a batch.
func boolWord(b bool) uint64 {
	if b {
		return 1
	}
	return 0
}

// Prepared is a list of calls in C memory, made once by Prepare, that
// Run runs again and again in one call into C each time. A call can get
// new argument values between the runs (SetInt, SetString, ...), and
// each call with a result writes it into a slot of the Prepared, which
// Int, Float, Bool, and String read after a Run: a result costs no call
// of its own into C.
type Prepared struct {
	u     *App
	list  batch
	sc    scratch          // the strings and the options of the calls
	calls []int            // the word of the op of each call
	slots []int            // the first word of the slot of each result
	res   *C.uint64_t      // the slots
	nres  int              // words of res
	own   []unsafe.Pointer // the strings of SetString
}

// ErrNested is the error of a Prepare in a Batch or in a Prepare.
var ErrNested = errors.New("ztk: Prepare in a Batch or a Prepare")

// Prepare records the calls of f in a Prepared, and runs none of them.
// Each call of f with no callback argument goes in the list in its
// order, and a call with a result gives a zero value in f: its result
// is the next slot of the Prepared, from 0. A call with a callback
// argument does not go in the list. The strings and the options of the
// calls stay in the C memory of the Prepared until Close.
func (u *App) Prepare(f func()) (*Prepared, error) {
	if u.bat != nil || u.prep != nil {
		return nil, ErrNested
	}
	p := &Prepared{u: u}
	saved := u.sc
	u.sc = scratch{hold: 1}
	u.bat = &p.list
	u.prep = p
	defer func() {
		p.sc = u.sc
		p.sc.hold = 0
		u.sc = saved
		u.bat = nil
		u.prep = nil
		u.batErr = nil
	}()
	f()
	if u.batErr != nil {
		err := u.batErr
		p.list.release()
		u.sc.release()
		return nil, err
	}
	if p.nres > 0 {
		p.res = (*C.uint64_t)(C.calloc(C.size_t(p.nres), 8))
	}
	return p, nil
}

// queueResult puts a call with a result in the list of the Prepared,
// with the next slot of words words.
func (u *App) queueResult(op uint64, words int, args ...uint64) error {
	p := u.prep
	slot := p.nres
	p.nres += words
	p.slots = append(p.slots, slot)
	return u.queue(op, append(args, uint64(slot))...)
}

// Run runs the calls of the Prepared, in their order, in one call into
// C. The first call that fails stops the list, and Run gives its error.
func (p *Prepared) Run() error {
	if p.list.n == 0 {
		return nil
	}
	var done C.size_t
	return p.u.check(C.ztk_batch_run(p.u.abi(), p.list.buf, C.size_t(p.list.n), &done, p.res, C.size_t(p.nres)))
}

// Calls gives the count of the calls of the Prepared.
func (p *Prepared) Calls() int { return len(p.calls) }

// word gives the argument arg of the call call, from 0, as Prepare put
// it: after the handle of the widget for a call of a widget.
func (p *Prepared) word(call, arg int) *uint64 {
	if call < 0 || call >= len(p.calls) {
		panic("ztk: Prepared: no call " + strconv.Itoa(call))
	}
	end := p.list.n
	if call+1 < len(p.calls) {
		end = p.calls[call+1]
	}
	i := p.calls[call] + 1 + arg
	if arg < 0 || i >= end {
		panic("ztk: Prepared: no argument " + strconv.Itoa(arg) + " of call " + strconv.Itoa(call))
	}
	return &unsafe.Slice((*uint64)(unsafe.Pointer(p.list.buf)), p.list.n)[i]
}

// SetInt gives the argument arg of the call call the int v for the next
// runs. The arguments of a call of a widget start with its handle at 0.
func (p *Prepared) SetInt(call, arg int, v int) { *p.word(call, arg) = uint64(int64(v)) }

// SetFloat gives the argument arg of the call call the float v.
func (p *Prepared) SetFloat(call, arg int, v float64) { *p.word(call, arg) = floatWord(v) }

// SetBool gives the argument arg of the call call the bool v.
func (p *Prepared) SetBool(call, arg int, v bool) { *p.word(call, arg) = boolWord(v) }

// SetString gives the argument arg of the call call the text v, in C
// memory of the Prepared until Close.
func (p *Prepared) SetString(call, arg int, v string) {
	w := p.word(call, arg)
	c := C.CString(v)
	p.own = append(p.own, unsafe.Pointer(c))
	*w = uint64(uintptr(unsafe.Pointer(c)))
}

// SetWidget gives the argument arg of the call call the widget v, such
// as the widget of the call at 0.
func (p *Prepared) SetWidget(call, arg int, v Widget) error {
	h, err := p.u.handle(v)
	if err != nil {
		return err
	}
	*p.word(call, arg) = uint64(h)
	return nil
}

// Results gives the count of the results of the Prepared.
func (p *Prepared) Results() int { return len(p.slots) }

func (p *Prepared) slot(k int) []uint64 {
	if k < 0 || k >= len(p.slots) {
		panic("ztk: Prepared: no result " + strconv.Itoa(k))
	}
	return unsafe.Slice((*uint64)(unsafe.Pointer(p.res)), p.nres)[p.slots[k]:]
}

// Int gives the result k, from 0, of the last Run: a result of a call
// that gives an int.
func (p *Prepared) Int(k int) int { return int(int64(p.slot(k)[0])) }

// Float gives the result k of the last Run, of a call that gives a float.
func (p *Prepared) Float(k int) float64 { return math.Float64frombits(p.slot(k)[0]) }

// Bool gives the result k of the last Run, of a call that gives a bool.
func (p *Prepared) Bool(k int) bool { return p.slot(k)[0] != 0 }

// String gives the result k of the last Run, of a call that gives a
// text, as a copy.
func (p *Prepared) String(k int) string {
	s := p.slot(k)
	if s[0] == 0 {
		return ""
	}
	return C.GoStringN(C.ztk_go_text(C.uintptr_t(s[0])), C.int(s[1]))
}

// Close frees the C memory of the Prepared.
func (p *Prepared) Close() {
	p.list.release()
	p.sc.release()
	C.free(unsafe.Pointer(p.res))
	p.res = nil
	for _, c := range p.own {
		C.free(c)
	}
	p.own = nil
}
