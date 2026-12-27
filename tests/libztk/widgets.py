# A widget-heavy window: 40 rows of label, entry, combobox, check, and
# scale, a treeview with 500 rows, a text with 200 lines, and a notebook.
# tools/libztk/bench.tcl runs it with --exit, which prints the time.
# Then it checks that options of the widgets have the types of Tk
# (ztk#885).
import tkinter as tk, sys, time
from tkinter import ttk
t0 = time.perf_counter()
root = tk.Tk(); root.title("Widgets")
nb = ttk.Notebook(root); nb.pack(fill="both", expand=True)
f1 = ttk.Frame(nb); nb.add(f1, text="Form")
for i in range(40):
    ttk.Label(f1, text=f"Field {i}").grid(row=i, column=0, sticky="w")
    e = ttk.Entry(f1); e.insert(0, f"value {i}"); e.grid(row=i, column=1)
    ttk.Combobox(f1, values=["a", "b", "c"]).grid(row=i, column=2)
    ttk.Checkbutton(f1, text="on").grid(row=i, column=3)
    ttk.Scale(f1, from_=0, to=100).grid(row=i, column=4)
f2 = ttk.Frame(nb); nb.add(f2, text="Tree")
tv = ttk.Treeview(f2, columns=("a", "b"))
for i in range(500):
    tv.insert("", "end", text=f"row {i}", values=(i, i * i))
tv.pack(fill="both", expand=True)
f3 = ttk.Frame(nb); nb.add(f3, text="Text")
tx = tk.Text(f3)
for i in range(200):
    tx.insert("end", f"line {i} of the text widget\n")
tx.pack(fill="both", expand=True)
root.update()
import resource
print(f"built in {time.perf_counter() - t0:.3f} s rss {resource.getrusage(resource.RUSAGE_SELF).ru_maxrss} KB", file=sys.stderr)

def check(widget, option, want):
    got = widget[option]
    assert type(got) is type(want) and got == want, f"{widget.winfo_class()} -{option}: {got!r}, not {want!r}"

check(e, "exportselection", 1)
check(tx, "undo", 0)
check(tk.Label(f1, borderwidth=3), "borderwidth", 3)
check(tk.Scale(f1, from_=2.5, to=4), "from", 2.5)
check(tk.Scale(f1, to=4), "to", 4.0)
check(ttk.Scale(f1, to=4), "to", 4)
check(tk.Button(f1, borderwidth=2.5), "borderwidth", 2.5)
check(tk.Checkbutton(f1, offvalue=2.5), "offvalue", 2.5)
check(tk.Checkbutton(f1, onvalue=3), "onvalue", 3)
check(ttk.Label(f1, width=402), "width", 402)
check(ttk.Label(f1, padding=0), "padding", (0,))
check(ttk.Combobox(f1, height=5), "height", 5)
check(ttk.Label(f1, wraplength=403.4), "wraplength", 403.4)
check(ttk.Label(f1, wraplength="10c"), "wraplength", "10c")
# The text of a program stays a str, also when it looks like a number.
check(tk.Checkbutton(f1, onvalue="on"), "onvalue", "on")
check(tk.Button(f1, text="7"), "text", "7")
check(ttk.Label(f1, text="7"), "text", "7")
check(ttk.Combobox(f1, values=["a", "b", "c"]), "values", ("a", "b", "c"))
check(tv, "columns", ("a", "b"))
check(tk.Canvas(f1, width=30), "width", "30")
# So do the id and the text of a row, the text of a heading, and the label
# of a menu entry: a program finds its own strings again.
t2 = ttk.Treeview(f2, columns=("a",))
t2.insert("", "end", iid="1", text="7")
t2.selection_set("1")
t2.heading("a", text="9")
menu = tk.Menu(root, tearoff=0)
menu.add_command(label="3")
got = (t2.selection(), t2.get_children(), t2.item("1")["text"], t2.item("1", "text"),
       t2.heading("a", "text"), t2.next("1"), menu.entrycget(0, "label"))
want = (("1",), ("1",), "7", "7", "9", "", "3")
assert got == want, f"the texts of a program: {got!r}, not {want!r}"
# An int stays an int, and the string "3" stays a string (ztk#2515).
check(ttk.Label(f1, text=0), "text", 0)
check(tk.Checkbutton(f1, onvalue="3"), "onvalue", "3")
check(ttk.Combobox(f1, height="5"), "height", "5")
assert t2.insert("", "end", iid=0) == 0
# So do bytes: in a call and back, in an image, and in the id of a row.
raw = b"a\xff\x00\xe2"
assert root.tk.call("set", "raw", raw) == raw and root.tk.call("set", "raw") == raw
ppm = b"P6\n1 1\n255\n\xff\x01\x80"
check(tk.PhotoImage(master=root, data=ppm), "data", ppm)
t2.insert("", "end", iid=b"b\xff")
t2.selection_set((b"b\xff",))
assert t2.selection() == (b"b\xff",)
b = ttk.Button(f1)
b.state(["active"])
assert b.state() == ("active",)
# A command that a program deletes lets go of its function at once (ztk#2518).
import weakref
def called(): return 1
gone = weakref.ref(called)
root.tk.createcommand("called", called)
del called
assert gone() is not None and root.tk.call("called") == 1
root.tk.deletecommand("called")
assert gone() is None, "a deleted command keeps its function"
print("types ok", file=sys.stderr)
if "--exit" in sys.argv:
    root.destroy()
else:
    root.mainloop()
