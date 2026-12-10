// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause

package ztk

import "strconv"

// AddCommand adds an entry that calls f when the user picks it.
func (m Menu) AddCommand(label string, f func(Widget)) error {
	_, err := m.ui.Eval(m.Path, "add", "command", "-label", label, "-command", m.ui.command(m.Widget, f))
	return err
}

// AddCheckbutton adds an entry with a check mark: on while v is true.
func (m Menu) AddCheckbutton(label string, v *Var[bool]) error {
	_, err := m.ui.Eval(m.Path, "add", "checkbutton", "-label", label, "-variable", v.Name)
	return err
}

// AddRadiobutton adds one choice of a group: a pick puts value in v.
func (m Menu) AddRadiobutton(label, value string, v *Var[string]) error {
	_, err := m.ui.Eval(m.Path, "add", "radiobutton", "-label", label, "-value", value, "-variable", v.Name)
	return err
}

// AddSeparator adds a line between entries.
func (m Menu) AddSeparator() error {
	_, err := m.ui.Eval(m.Path, "add", "separator")
	return err
}

// AddCascade adds an entry that opens sub, a menu whose parent is m.
func (m Menu) AddCascade(label string, sub Menu) error {
	_, err := m.ui.Eval(m.Path, "add", "cascade", "-label", label, "-menu", sub.Path)
	return err
}

// Invoke picks the entry at, from 0, as the user would.
func (m Menu) Invoke(at int) error {
	_, err := m.ui.Eval(m.Path, "invoke", strconv.Itoa(at))
	return err
}

// Count gives the count of entries, with the tear-off line when there
// is one.
func (m Menu) Count() (int, error) {
	s, err := m.ui.Eval(m.Path, "index", "end")
	if err != nil || s == "none" {
		return 0, err
	}
	n, err := strconv.Atoi(s)
	return n + 1, err
}

// Attach makes m the menu bar of window, such as u.Root().
func (m Menu) Attach(window Widget) error {
	_, err := m.ui.Eval(window.Path, "configure", "-menu", m.Path)
	return err
}
