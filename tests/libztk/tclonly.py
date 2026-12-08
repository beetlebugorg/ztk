# tkinter.Tcl() with no Tk, on the notifier of ztcl (#1680): the after of
# the interp runs in dooneevent, a call from a thread during mainloop,
# and the Python types of the results.
import threading, tkinter
t = tkinter.Tcl()
fired = []
t.after(20, lambda: fired.append(1))
for _ in range(500):
    if fired:
        break
    t.dooneevent(0)
print("after", fired)
print("double", repr(t.call("set", "y", 2.5)), repr(t.call("list", 2.5, 3)))
print("bignum", repr(t.call("expr", "2**70")), repr(t.call("set", "x", -2**80)))
root = tkinter.Tk()
got = []
th = threading.Thread(target=lambda: got.append(root.tk.call("expr", "6*7")))
def poll():
    if got:
        root.quit()
    else:
        root.after(10, poll)
root.after(10, th.start)
root.after(10, poll)
root.after(5000, root.quit)
root.mainloop()
th.join(5)
print("thread", got)
root.destroy()
