# SPDX-License-Identifier: BSD-2-Clause
"""Checks the command reference of docs/commands/ against the source.

1. Each command that src/ registers (`it.register("ztk::...")`, a
   `proc ::ztk::NAME` of src/library/, and a class or proc of
   src/native/ios/, also with the namespace ztk::android) has an entry
   in COMMANDS of tools/build-docs.py, and each entry has a page.
   INTERNAL lists the commands with no page. ALIASES maps a second name
   of a command to the name of its page.
2. Each page has these headings in this order: the name of the command
   as the h1, then Synopsis, Arguments, Return value, Errors, Platforms,
   Example, and See also.
3. docs/commands/README.md links to each page.
3a. The section Synopsis is one `tcl` block, with each placeholder in
   capitals and each optional part in `?...?`: no `<name>` and no
   `[-option]`. The first table of the section Arguments has the columns Name,
   Type, Default, and Description (WRITING.md, "Commands in the docs").
4. With a ztk program, the block of the section Example of each page
   runs in `ztk --headless` with no error, in a new folder, or in
   tests/wasm for the pages of ztk::wasm::, which run hello.wasm. The
   pages of ztk::ios and ztk::android are skipped: each namespace exists
   only in an app on its phone.

Use: python3 -I tools/check-commands.py [zig-out/bin/ztk]
"""

import importlib.util
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("build_docs", ROOT / "tools" / "build-docs.py")
docs = importlib.util.module_from_spec(spec)
sys.dont_write_bytecode = True
spec.loader.exec_module(docs)

HEADINGS = ["Synopsis", "Arguments", "Return value", "Errors", "Platforms", "Example", "See also"]
# Commands with no page of their own: the helpers of ztk itself, and the
# classes of ztk::ios that a script gets from another command. The page
# of ztk::ios has the methods of Object, Container, and Navigable, the
# page of ztk::ios::alert has Alert, the page of ztk::ios::photos has
# PhotoPicker, and the page of ListScreen has Cell.
INTERNAL = {"ztk::ios::_view", "ztk::wasm::utf8", "ztk::ios::Object", "ztk::ios::Container",
            "ztk::ios::Navigable", "ztk::ios::Alert", "ztk::ios::PhotoPicker", "ztk::ios::Cell", "ztk::ios::TextInput"}
# The steps of ztk::wasm::run in src/library/wasm/host.tcl.
INTERNAL |= {f"ztk::wasm::{n}" for n in ("boot", "Call", "color", "command", "device_event", "device_grant", "enum", "event", "f64s", "fail",
                                         "put_f64s", "put_str", "start", "str", "words")}
# The classes that the Android backend lacks: they give `bad kind`, and
# the page of ztk::android says so.
INTERNAL |= {"ztk::android::TabScreen", "ztk::android::TextView", "ztk::android::TextInput", "ztk::android::TkScreen", "ztk::android::DatePicker",
             "ztk::android::photos"}
# The procs of the program `ztk code claude` (src/library/code_claude.tcl).
# The second names of a command: the page of the first name covers each.
ALIASES = {"ztk::flex": "flex"}
INTERNAL_NS = ("ztk::priv::", "ztk::dialog::", "ztk::claude::", "ztk::wasm::glue::", "ztk::wasm::tk::", "ztk::wasm::native::")


def registered():
    names = set()
    for f in (ROOT / "src").rglob("*.zig"):
        names.update(re.findall(r'\bregister\("((?:ztk|tkdnd)::[A-Za-z0-9_:]+)"', f.read_text(encoding="utf-8")))
    for f in (ROOT / "src" / "library").rglob("*.tcl"):
        names.update(re.findall(r"^proc (?:::)?(ztk::[A-Za-z0-9_:]+)", f.read_text(encoding="utf-8"), re.M))
    for f in (ROOT / "src" / "native" / "ios").glob("*.tcl"):
        text = f.read_text(encoding="utf-8")
        names.update(re.findall(r"^(?:oo::class create|proc) (?:::)?(ztk::ios::[A-Za-z][A-Za-z0-9_]*)", text, re.M))
    # Android loads the same scripts with ztk::android in place of ztk::ios
    # (src/native/command.zig).
    names |= {n.replace("ztk::ios", "ztk::android", 1) for n in names if n.startswith("ztk::ios")}
    internal = INTERNAL | {n.replace("ztk::ios", "ztk::android", 1) for n in INTERNAL}
    return {ALIASES.get(n, n) for n in names if n not in internal and not n.startswith(INTERNAL_NS) and "::_" not in n}


def main():
    ztk = str(Path(sys.argv[1]).resolve()) if len(sys.argv) > 1 else None
    listed = [n for _, names in docs.COMMANDS for n in names]
    bad = []
    for n in sorted(registered() - set(listed)):
        bad.append(f"{n}: no entry in COMMANDS of tools/build-docs.py, and no page")
    index = (ROOT / "docs/commands/README.md").read_text(encoding="utf-8")
    examples = []
    for n in listed:
        src = docs.command_source(n)
        path = ROOT / src
        if not path.is_file():
            bad.append(f"{n}: no page {src}")
            continue
        text = path.read_text(encoding="utf-8")
        prose = re.sub(r"^```.*?^```", "", text, flags=re.M | re.S)
        h1 = re.findall(r"^# (.*)$", prose, re.M)
        if h1 != [f"`{n}`"]:
            bad.append(f"{src}: the h1 must be `{n}` in backticks")
        found = re.findall(r"^## (.*)$", prose, re.M)
        if found != HEADINGS:
            bad.append(f"{src}: the headings are {found}, and must be {HEADINGS}")
        syn = re.search(r"^## Synopsis\n+(.*?)(?=^## )", text, re.M | re.S)
        if syn and not re.fullmatch(r"```tcl\n.*?\n```\s*", syn.group(1), re.S):
            bad.append(f"{src}: the section Synopsis must be one tcl block")
        elif syn and re.search(r"<[a-z][\w-]*>|\[-", syn.group(1)):
            bad.append(f"{src}: a synopsis has a placeholder in <> or an option in []: use capitals and ?-option VALUE?")
        args = re.search(r"^## Arguments\n(.*?)(?=^## )", prose, re.M | re.S)
        # The first table of the section; a later table, such as one of events, has its own columns.
        for head in re.findall(r"^(\|.*\|)\n\|[-:| ]+\|$", args.group(1) if args else "", re.M)[:1]:
            if [c.strip() for c in head.strip("|").split("|")] != ["Name", "Type", "Default", "Description"]:
                bad.append(f"{src}: the table of Arguments must have the columns Name, Type, Default, and Description")
        link = posixpath_rel(src)
        if f"]({link})" not in index:
            bad.append(f"docs/commands/README.md: no link to {link}")
        # A live marker such as `<!-- live; resize: ... -->` can come before the block.
        m = re.search(r"^## Example\n+(?:<!-- [^\n]* -->\n+)?```tcl\n(.*?)```", text, re.M | re.S)
        if not m:
            bad.append(f"{src}: the section Example has no tcl block")
        elif not n.startswith(("ztk::ios", "ztk::android")):
            examples.append((src, m.group(1)))
    if ztk:
        with tempfile.TemporaryDirectory() as work:
            for src, code in examples:
                f = Path(work) / "example.tcl"
                # LF on each system: a CR after a backslash at the end of a
                # line would end the line on Windows.
                f.write_text(code + "\nupdate\nexit 0\n", encoding="utf-8", newline="\n")
                # The examples of ztk::wasm:: run the module tests/wasm/hello.wasm.
                cwd = ROOT / "tests" / "wasm" if src.startswith("docs/commands/wasm/") else work
                r = subprocess.run([ztk, "--headless", str(f)], cwd=cwd, capture_output=True, text=True, timeout=60)
                if r.returncode != 0:
                    bad.append(f"{src}: the example fails: {(r.stdout + r.stderr).strip()[-300:]}")
    if bad:
        raise SystemExit("the command reference:\n" + "\n".join(bad))
    print(f"checked {len(listed)} command pages" + (f" and ran {len(examples)} examples" if ztk else ""))


def posixpath_rel(src):
    return src[len("docs/commands/"):]


if __name__ == "__main__":
    main()
