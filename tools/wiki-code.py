#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""Prints one code block of a page of the Tcler's Wiki.

Use: python3 -I tools/wiki-code.py PAGE.html N
     python3 -I tools/wiki-code.py --self-test

PAGE.html is the HTML of a page of wiki.tcl-lang.org. The wiki puts each
code block in an element `<pre id='mkup_code_N' ...>`, with the words of
the code in `<span>` elements for the colors. This tool reads block N,
counted from 0, drops each tag, turns each character entity back into
its character, and prints the code with a newline at the end.
tools/fetch-apps.sh uses it for an app of tests/apps/pins.txt whose code
is on a page of the wiki, and checks the SHA-256 of the result.
"""

import html
import re
import sys


def block(page: str, n: int) -> str:
    """The code of block n of the HTML of a page."""
    m = re.search(r"<pre id='mkup_code_%d'[^>]*>(.*?)</pre>" % n, page, re.S)
    if m is None:
        raise ValueError(f"the page has no code block {n}")
    code = html.unescape(re.sub(r"<[^>]+>", "", m.group(1)))
    return code.rstrip("\n") + "\n"


def self_test() -> None:
    page = (
        "<p>text</p><pre id='mkup_code_0' class='sh_tcl'>"
        "<span class='sh_keyword'>set</span> a &lt;b&gt; &amp;\n</pre>"
        "<pre id='mkup_code_1' class='sh_tcl'>puts &quot;x&quot;</pre>"
    )
    assert block(page, 0) == "set a <b> &\n", block(page, 0)
    assert block(page, 1) == 'puts "x"\n', block(page, 1)
    try:
        block(page, 2)
    except ValueError:
        pass
    else:
        raise AssertionError("block 2 does not exist")
    print("ok: wiki-code self test")


def main() -> int:
    if sys.argv[1:] == ["--self-test"]:
        self_test()
        return 0
    if len(sys.argv) != 3:
        print("use: wiki-code.py PAGE.html N | --self-test", file=sys.stderr)
        return 2
    with open(sys.argv[1], encoding="utf-8") as f:
        page = f.read()
    try:
        code = block(page, int(sys.argv[2]))
    except ValueError as e:
        print(f"wiki-code: {e}", file=sys.stderr)
        return 1
    sys.stdout.write(code)
    return 0


if __name__ == "__main__":
    sys.exit(main())
