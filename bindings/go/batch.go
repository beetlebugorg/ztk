// SPDX-License-Identifier: BSD-2-Clause

package ztk

/*
#include <stdlib.h>
#include "ztk.h"
*/
import "C"

import (
	"math"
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
	if b.n+1+len(args) > b.cap {
		c := max(2*b.cap, 256, b.n+1+len(args))
		b.buf = (*C.uint64_t)(C.realloc(unsafe.Pointer(b.buf), C.size_t(c*8)))
		b.cap = c
	}
	l := unsafe.Slice((*uint64)(unsafe.Pointer(b.buf)), b.cap)
	l[b.n] = op
	copy(l[b.n+1:], args)
	b.n += 1 + len(args)
	if b.n >= batchFlush {
		u.flush()
	}
	return nil
}

// flush runs the list of the Batch in one call into C. A callback of
// the calls runs its own calls at once, so the batch is off while the
// list runs.
func (u *App) flush() {
	b := u.bat
	if b == nil || b.n == 0 {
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
