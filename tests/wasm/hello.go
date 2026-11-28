// The hello app: a label, an entry, and a button. The button writes a
// greeting with the text of the entry into the label.
package main

import "ztkdemo/tk"

//go:wasmexport app_init
func appInit() {
	root := tk.Root()
	root.SetTitle("Hello from Go")
	msg := tk.NewLabel(root, tk.Opts{ID: "msg", Text: "Type a name."})
	name := tk.NewEntry(root, tk.Opts{ID: "name", Width: 24})
	greet := tk.NewButton(root, tk.Opts{ID: "greet", Text: "Greet", Command: func() {
		msg.SetText("Hello, " + name.Get() + ", from Go!")
	}})
	pad := tk.Pack{PadX: 16, PadY: 8}
	msg.Pack(pad)
	name.Pack(pad)
	greet.Pack(pad)
}

func main() {}
