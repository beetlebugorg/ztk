# Design: ask for a capability at its first use (ztk#1937)

A ztk app with a window that uses a capability it does not have shows an
error now. With this design, ztk asks the user in a dialog at the first
use, as a browser does for a permission, and the command runs again.
This page is the plan. It names the parts of ztk and the one hook that
ztcl must add. Both kinds are in `src/capask.zig`, kind 2 on the hook
`Interp.net_ask` of ztcl#2104.

## The two kinds of use

1. **A command of a capability that is absent**, such as `socket`,
   `exec`, or `ztcl::audio::sound`. ztcl calls the command `unknown` for
   a name with no command. The table of `errreport.missing` gives the
   capability of each name.
2. **A connection that the network policy refuses.** `socket` (and each
   module of ztcl that connects through it) checks each address against
   `Interp.net`, and `sock.denied` raises the error
   `ZTCL NET DENIED` at once.

## When ztk asks

ztk asks only when each of these holds. Otherwise the error stays as it
is now, with the hint of `--allow` (`errreport`).

- The run has a window (`ztk script.tcl` or `ztk run` with a display),
  and no `--headless`.
- The interpreter is the main interpreter. A child interpreter never has
  more than its parent, so a use in a child gets the error.
- The app is not a bundle. A bundle fixed its capabilities at
  `ztk bundle` (`bundle.start`).
- The user did not answer "Don't allow" for this capability (or this
  host and port) in this run.
- No dialog of ztk is open now. A use during the dialog gets the error.

## Kind 1: a command of an absent capability (ztk alone)

ztk puts a native command in `Interp.missing`, the command of ztcl for a
name with no command, in the main interpreter of a run with a window,
before the script runs. It gets the words of the command.

1. `errreport.missing` gives the capability of the first word. A name
   with no capability, or a case of the list above, goes to the
   `unknown` of before (the native `unknown` of ztcl, which runs the
   `unknown` of the script when the script has one), with the same words.
2. ztk shows the dialog (below) and waits in a nested event loop, as
   `tk_messageBox` does.
3. "Allow once" or "Always allow": ztk calls `Interp.allow(bits)` of
   ztcl with the bit of the capability, then evaluates the words again
   and returns their result. So the script sees no error. "Always
   allow" also writes the store (below).
4. "Don't allow": ztk notes the capability for the run and returns the
   error of now: `invalid command name "socket"`, with the hint.

A `proc unknown` of the script gets each other name, but not a name of
a capability: ztk asks first. A script cannot hide the question in its
`unknown`.

## Kind 2: a refused connection (the hook of ztcl)

ztcl had no way for an embedder to answer a refusal before the error.
The request to ztcl, which ztcl#2104 added as `Interp.net_ask` and
`net_ask_ctx`:

- A field of `Interp`, for example
  `net_ask: ?struct { ctx: *anyopaque, f: *const fn (ctx, it: *Interp, host: []const u8, port: u16) bool }`,
  that the root interpreter has and a child interpreter does not use.
- Each place that calls `sock.denied` (and each other place that refuses
  a host or an address for the policy, such as the DNS step in
  `prepare`) calls the hook first with the host word and the port, when
  the hook is set and the interpreter is the root. When the hook returns
  true, the embedder has changed `Interp.net` (a rule for the host and
  the port), and ztcl checks the policy again. When it returns false,
  ztcl raises the error of now.
- The hook runs on the thread of the interpreter, inside the command, so
  the embedder can run a nested event loop for the dialog. ztcl does not
  call it from a DNS thread or a thread of `thread::create`.
- `-async` and `-server`: the hook runs at the check before the connect
  or the bind, as the error does now.

With the hook, ztk shows the dialog with the host and the port. "Allow
once" adds a rule for the host and the port to `Interp.net` for the run.
The first rule keeps the loopback of the policy `loopback`. The
connection then opens with the new policy. "Don't allow" notes the host
and the port for the run. The dialog of a connection has no "Always
allow": the key `net` of a project keeps a policy, with the consent of
`ztk run` (`runperm.zig`), and one place for a policy is simpler to
check than two.

## The dialog

- A modal toplevel of ztk in the look of the app (Ember), over the main
  window, with the name of the app (the name of the project, or the path
  of the script) and the request in plain words: "connect to
  huggingface.co:443", "use the microphone", "run other programs".
- The words of each capability come from one table beside
  `errreport.missing`.
- For a capability that gives the full power of the user (`exec`,
  `interp` with `-unsafe`, `file` outside the folder, `thread`), the
  dialog shows the warning of the question of `ztcl run`
  (`ztcl.consent`), so the two texts are the same.
- The buttons: "Allow once", "Always allow", and "Don't allow". Escape
  and the close button of the window are "Don't allow". The default
  button is "Don't allow".

## The store of "Always allow"

ztk uses `ztcl.consent.readStore` and `saveStore`, with the lines of
`ztcl.scriptallow`, so `ztk run`, `ztcl run`, and the dialog share
`~/.ztcl_allow` with the same rules: an answer holds for the real path
of the folder (or the script) and the hash of the code. A next run reads
the store at the start, as it does now, so a capability that the user
always allowed is on from the start.

## Security

- **Real input only.** The buttons of the dialog act on a click or a key
  from the backend. `event generate`, `ztk::inject` of the script, and
  `ztk::touch` do not reach the dialog: the dispatch of ztk drops a
  synthetic event that targets a widget of the dialog. A test turns on a
  forced flag of the headless backend to drive the dialog.
- **One dialog for each capability, host, and port in a run.** After
  "Don't allow", ztk asks no more for it in the run, so a loop cannot
  flood the user. A second use while the dialog is open gets the error.
- **No grant to a child.** A child interpreter gets the error, and the
  dialog does not change the capabilities of a child that exists.
- **No dialog without a window**: `--headless`, no display, and a run
  under `ztk test` keep the error.
- The dialog cannot be drawn over by the app: it is a toplevel of ztk,
  above the windows of the app, and the app cannot reconfigure it (its
  path is not in the tree of `.`).

## The order of the work

1. ztk: kind 1 (`::unknown`, the dialog, the store, the forced flag of
   the test), with docs: the capability pages, `SECURITY.md`, and
   `docs/differences.md`.
2. ztcl: the hook `net_ask` (a request to the ztcl session).
3. ztk: kind 2 on the hook, once the pin of ztk has it.

## Tests

- Headless with the forced flag: a script calls `socket` with no
  capability; the test clicks "Allow once"; the call returns a channel,
  and a second call shows no dialog. "Don't allow" gives the error of
  now, and a second call shows no dialog.
- `event generate` on a button of the dialog leaves the dialog open.
- `--headless` with no flag: no dialog, the error of now.
- A child interpreter: the error, no dialog.
- "Always allow" writes one line to a store in a temporary `HOME`, and a
  second run starts with the capability.
