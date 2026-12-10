// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause

package ztk

/*
#include <stdlib.h>
#include "ztk.h"
*/
import "C"

import (
	"fmt"
	"strconv"
	"unsafe"
)

// Var is a variable that holds the value of a widget, such as the text
// of an entry (TextVariable) or the state of a checkbutton (Variable).
// Each widget with the variable shows it, and a change in a widget
// changes it. It is a ztk_var of the C ABI: a bool is "1" or "0".
type Var[T string | bool | int | float64] struct {
	ui *App
	h  C.ztk_var
	// Name is the full name of the Tcl variable, for Eval.
	Name string
}

// NewVar makes a variable with the value initial (ztk_var_new).
func NewVar[T string | bool | int | float64](u *App, initial T) (*Var[T], error) {
	s := C.CString(text(initial))
	defer C.free(unsafe.Pointer(s))
	var h C.ztk_var
	if err := u.check(C.ztk_var_new(u.abi(), s, &h)); err != nil {
		return nil, err
	}
	return &Var[T]{ui: u, h: h, Name: fmt.Sprintf("::ztk::abi::v%d", uint64(h))}, nil
}

// Get gives the value (ztk_var_get).
func (v *Var[T]) Get() (T, error) {
	var x T
	var out *C.char
	var n C.size_t
	if err := v.ui.check(C.ztk_var_get(v.ui.abi(), v.h, &out, &n)); err != nil {
		return x, err
	}
	s := C.GoStringN(out, C.int(n))
	var err error
	switch p := any(&x).(type) {
	case *string:
		*p = s
	case *bool:
		*p = s != "" && s != "0"
	case *int:
		*p, err = strconv.Atoi(s)
	case *float64:
		*p, err = strconv.ParseFloat(s, 64)
	}
	return x, err
}

// Set sets the value: each widget with the variable shows it (ztk_var_set).
func (v *Var[T]) Set(x T) error {
	s := C.CString(text(x))
	defer C.free(unsafe.Pointer(s))
	return v.ui.check(C.ztk_var_set(v.ui.abi(), v.h, s))
}

// Watch calls f after each write of the variable, by a widget or by Set
// (ztk_var_watch), and gives the id of the watch for Unwatch.
func (v *Var[T]) Watch(f func(w Widget)) (string, error) {
	fC, fData := v.ui.callback(f)
	var out *C.char
	var n C.size_t
	if err := v.ui.check(C.ztk_var_watch(v.ui.abi(), v.h, fC, fData, &out, &n)); err != nil {
		return "", err
	}
	return C.GoStringN(out, C.int(n)), nil
}

// Unwatch ends the watch id of Watch, and frees its callback
// (ztk_var_unwatch).
func (v *Var[T]) Unwatch(id string) error {
	s := C.CString(id)
	defer C.free(unsafe.Pointer(s))
	return v.ui.check(C.ztk_var_unwatch(v.ui.abi(), v.h, s))
}

// text is the text of a value of a Var.
func text[T string | bool | int | float64](x T) string {
	switch y := any(x).(type) {
	case string:
		return y
	case bool:
		if y {
			return "1"
		}
		return "0"
	case int:
		return strconv.Itoa(y)
	case float64:
		return strconv.FormatFloat(y, 'g', -1, 64)
	}
	return ""
}

// Variable makes a variable of the default app of Init with the value
// initial: ztk.Variable("Ada").
func Variable[T string | bool | int | float64](initial T) (*Var[T], error) {
	return NewVar(Default(), initial)
}
