// SPDX-License-Identifier: BSD-2-Clause

package ztk

import "strconv"

// Tab gives the options of the tab of a page of a Notebook. An empty
// field keeps its value.
type Tab struct {
	Text  *string
	State EditState
}

func (t Tab) words() []string {
	var w []string
	if t.Text != nil {
		w = append(w, "-text", *t.Text)
	}
	if t.State != "" {
		w = append(w, "-state", string(t.State))
	}
	return w
}

// Add adds page, a widget whose parent is the notebook, as the last
// page, with the tab t.
func (n Notebook) Add(page Widget, t Tab) error {
	_, err := n.ui.Eval(append([]string{n.Path, "add", page.Path}, t.words()...)...)
	return err
}

// Select shows page, as a click on its tab does.
func (n Notebook) Select(page Widget) error {
	_, err := n.ui.Eval(n.Path, "select", page.Path)
	return err
}

// Selected gives the number of the page that shows, from 0, or -1 with
// no page.
func (n Notebook) Selected() (int, error) {
	if c, err := n.Count(); err != nil || c == 0 {
		return -1, err
	}
	s, err := n.ui.Eval(n.Path, "index", "current")
	if err != nil {
		return -1, err
	}
	return strconv.Atoi(s)
}

// Count gives the count of pages.
func (n Notebook) Count() (int, error) {
	s, err := n.ui.Eval(n.Path, "index", "end")
	if err != nil {
		return 0, err
	}
	return strconv.Atoi(s)
}

// SetTab changes the tab of page.
func (n Notebook) SetTab(page Widget, t Tab) error {
	_, err := n.ui.Eval(append([]string{n.Path, "tab", page.Path}, t.words()...)...)
	return err
}

// Forget takes page out of the notebook. The widget stays, hidden.
func (n Notebook) Forget(page Widget) error {
	_, err := n.ui.Eval(n.Path, "forget", page.Path)
	return err
}
