#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# Fails when a tracked file or a file name has a local path or the name
# of an AI model or vendor. The name list is base64, so that this script
# does not match its own pattern. The words of the harness command of
# `code` are allowed, also in base64: its name, its files, its program,
# its config folder, and its hosts. The allowed words are in lowercase,
# and the lines go to lowercase before the check.
# Use: sh tools/check-repo.sh
set -eu
cd "$(dirname "$0")/.."
names=$(printf %s 'Y2xhdWRlfGFudGhyb3BpY3xmYWJsZXxvcHVzfHNvbm5ldHxoYWlrdXxvcGVuYWl8Y2hhdGdwdHxncHQtP1swLTldfGdlbWluaXxjb3BpbG90fGNvZGV4fGxsYW1hfG1pc3RyYWx8ZGVlcHNlZWt8cXdlbnxncm9r' | base64 -d)
allowed=$(printf %s 'enRjbDo6Y29kZTo6Y2xhdWRlfHp0azo6Y2xhdWRlfGNvZGVbIF8tXWNsYXVkZXxjbGF1ZGVbIC1dY29kZXxjbGF1ZGUtYXJnfGBjbGF1ZGVgfCJjbGF1ZGUifH4vXC5jbGF1ZGV8Y2xhdWRlX2NvbmZpZ19kaXJ8KGFwaVwufFwqXC4pPyhhbnRocm9waWN8Y2xhdWRlKVwuKGNvbXxhaSk=' | base64 -d)
paths='/(home|Users)/[A-Za-z0-9_.-]+|[A-Za-z]:\\Users\\'
rc=0
if git grep -nIE "$paths"; then
    echo "error: a tracked file has a local path" >&2
    rc=1
fi
if git grep -nIiE "\b($names)\b" | tr '[:upper:]' '[:lower:]' | sed -E "s#$allowed##g" | grep -iE "\b($names)\b"; then
    echo "error: a tracked file names an AI model or vendor" >&2
    rc=1
fi
if git ls-files | tr '[:upper:]' '[:lower:]' | sed -E "s#$allowed##g" | grep -iE "\b($names)\b"; then
    echo "error: a file name has an AI model or vendor" >&2
    rc=1
fi
# The version is the same in three places: build.zig.zon, the newest
# entry of CHANGELOG.md, and the home page. A release builds from the
# first one, so a stale value there stops the release after its tag.
zon=$(sed -n 's/^    \.version = "\(.*\)",$/\1/p' build.zig.zon | head -1)
log=$(sed -n 's/^## v\([0-9][^ ]*\).*/\1/p' CHANGELOG.md | head -1)
home=$(sed -n 's/.*<p class="facts">\([0-9][^ ]*\) .*/\1/p' docs/site/index.html | head -1)
if [ -z "$zon" ] || [ "$zon" != "$log" ] || [ "$zon" != "$home" ]; then
    echo "error: the versions differ: build.zig.zon \"$zon\", CHANGELOG.md \"$log\", the home page \"$home\"" >&2
    rc=1
fi
[ "$rc" -eq 0 ] && echo "check-repo: no local path, no restricted name, and one version ($zon)"
exit "$rc"
