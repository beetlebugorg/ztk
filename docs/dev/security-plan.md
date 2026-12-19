# Security plan

This plan describes how ztk keeps the docs site, the web build, the release pipeline, and the local programs secure as the code changes. [SECURITY.md](../../SECURITY.md) states the trust boundaries and the limits of each program.

## Goals

- No link runs Tcl code without an action of the reader.
- A browser script has no host file, network, or process access. Its memory file system has no saved files for shared code.
- Test hooks and debug parameters act only on a loopback host.
- Every WebAssembly script has a compute limit and a memory limit where the page runs code that a reader can edit.
- Each workflow action is pinned to a commit. Each workflow has the least permissions that it needs.
- A release has checked hashes and signatures, and a dry run before the tag.
- A security report goes through a private channel, gets a dated response, and closes with a test.

## Current baseline

| Area | State | Evidence |
|---|---|---|
| Playground links | A `#code=` link shows the code in the editor and waits for Run. Shared code runs with no saved files and with compute and memory limits. | `web/index.html`; `tests/playground-output.mjs` |
| Playground URL options | `?example=` must name a built-in example. The test hooks `?test`, `?pre`, and the DOM test inputs act only on a loopback host. | `web/index.html`; `tests/playground-output.mjs` |
| Browser sandbox | A web script has no host file, network, or process access. `ztk::webview` and `ztk::thread` need explicit grants. | [SECURITY.md](../../SECURITY.md); `tests/web-dom.mjs`; `tests/web-webview.mjs` |
| Limits | The playground sets 100,000,000 compute units and 256 MiB for each run. The `Interp` API has compute and memory limits. | `web/index.html`; `tests/web-dom.mjs` |
| Site build | The site check verifies the capability table of `SECURITY.md`, links, canonical tags, and the sitemap. Browser tests load the live demos, the playground, the search panel, the top bar, and the game pages. | `tools/site-check.tcl`; `tests/site.sh`; `.github/workflows/docs.yml` |
| CI permissions | The workflows use `permissions: contents: read` at the top level. The release and npm publish jobs add only the permissions that they need. | `.github/workflows/*.yml` |
| Actions | Most actions are pinned to a commit. Some workflows still use tags. | `gate.yml`, `docs.yml`, `.github/actions/gate-setup/action.yml` |

## Review loop

| When | What runs | Who | Record |
|---|---|---|---|
| Each change | The lander checks the build, unit tests, repository checks, CLI checks, docs checks, and the checks of the changed area. The reviewer uses the security checklist below. | Worker and coordinator | Land checks and review notes |
| Each site deploy | `tools/site-check.tcl` and the browser tests of the built site run before deploy. The deployed search panel check runs after deploy and opens an issue on failure. | Docs workflow | Workflow log and issue |
| Every week | The coordinator runs the security check: action pins, secret scanning alerts, new external URLs and scripts, new URL parameters, and open vulnerability reports. | Coordinator | A row in the security log |
| Every month | Run the fuzz and malformed input tests with new seeds. Review the DOM sinks, URL parameters, grants, and external requests of the web build and the docs site. Review new dependencies and action versions. | Worker and coordinator | A report in `docs/dev/` or an issue |
| Each release | Run the release dry run. Check the archive hashes, runtime signatures, and the claims of `SECURITY.md`. Check the deployed site after the tag. | Coordinator | Release run and checklist |
| Every quarter | Refresh the threat model, test the incident steps, review repository settings, and revise this plan. | Owner and coordinator | Updated plan and notes |

## Security checklist for each change

- Name each new URL parameter, query option, or hash format. State its allowed values. Never evaluate or fetch a value from the URL as code, a path, or a host without an allowlist.
- Keep test hooks on a loopback host or behind a test-only build. A production URL must not enable a hook.
- Show new text as text. Use `textContent` for data. If a code path needs HTML, escape it and test `<`, `>`, `&`, and quotes.
- Keep new grants and commands off by default. Document a new grant in `SECURITY.md`, and add a test that the command is absent without the grant.
- Give a new browser feature no host file, network, or process access. If it reaches a host, use the backend interface and an explicit grant.
- Set a compute limit and a memory limit on a page or API that runs code from a reader or from a link.
- Pin each new workflow action to a 40-character commit SHA. State the release in a comment. Prefer a local action in `.github/actions/`.
- Check a new external URL, script, font, or dependency for its license, owner, and update rule. Prefer a pinned file of this repository to a cross-origin script.
- Check each `postMessage`, `iframe`, and `window.open` path for its origin and its target window. Do not send commands with `targetOrigin` set to `"*"` to a page that can navigate elsewhere.
- Make the error or log text safe for a terminal or a log viewer. Keep secrets and tokens out of logs and query strings.
- Add a test for the failure path. For a security fix, reverse the fix in a copy and check that the test fails.

## Work items

| Priority | Item | Done when |
|---|---|---|
| Done | Stop automatic execution of `#code=` links. Gate playground test hooks to loopback. Validate `?example=`. Add limits and isolation for shared code. | `tests/playground-output.mjs` checks the shared link and a non-loopback page. |
| P1 | Gate the test hooks of the docs pages (`?livetest`, `?snippettest`, `?apptest`, and `?livescale`) to loopback hosts. | The docs browser tests pass on loopback, and a test shows that a non-loopback page ignores the hooks. |
| P1 | Pin each remaining action in `.github/workflows/` and `.github/actions/` to a commit SHA. | A repository check fails when a non-local `uses:` line has no 40-character SHA. |
| P1 | Add a `security` check to the land gate. It runs the playground shared-link and non-loopback tests, `tests/web-dom.mjs`, the capability checks, and the action pin check. | The lander runs the check on each change to `web/`, `docs/site/`, `tests/`, or `.github/`. |
| P1 | Review `ztk::webview` messages and iframes. Use a concrete origin for each message where the destination does not change, and keep `-html` and same-origin pages in an opaque origin. | A cross-origin navigation test shows that a page cannot receive a command for another page. |
| P1 | Decide whether shared playground code can write `/downloads`. Test that a shared link cannot read saved documents or start a download without a user action. | A test covers the decision, and `docs/web.md` states it. |
| P1 | Review the external `https://beetlebug.org/kit/menu.js` script. Self-host it or pin its bytes and integrity where the host allows it. | Each page has a documented source for each external script, or no external script on the docs pages. |
| P2 | Evaluate a Content-Security-Policy for the pages and the playground. Test it on a local copy of the site and record what inline scripts need. | A tested policy or a written decision that the site host cannot provide the needed headers. |
| P2 | Add a weekly `security.yml` workflow with read-only permissions, pinned actions, and a report of secret scanning, dependency review, action pins, and live-site checks. | The workflow opens an issue or writes a report on each scheduled run. |
| P2 | Add malformed-input tests for the URL hash, base64url code, example names, iframe posts, and the DOM text sinks. Fuzz the web parser and the Tcl-to-JavaScript text paths with new seeds each month. | The monthly run records its seeds and results. |
| P2 | Write the incident steps in [SECURITY.md](../../SECURITY.md) or a page under `docs/dev/`: receive a private report, acknowledge it, make a fix and a test, deploy, disclose, and write a postmortem. | The owner and coordinator run a tabletop test each quarter. |
| P3 | Review release signing keys, repository secrets, environment protection, and published provenance each release. | The release checklist has the result for each item. |

## Reports and decisions

- A vulnerability report goes through the private GitHub advisory link or the security email in [SECURITY.md](../../SECURITY.md). Do not open a public issue for a vulnerability.
- The coordinator assigns a severity and an owner. A live-site code execution bug gets a fix or a deploy block before the next site deploy. A lower severity gets an issue with a milestone.
- Each security change has a test that fails without the fix. Each site security change also has a line in `changes/`.
- Keep the decisions in this plan, the user-facing rules in [SECURITY.md](../../SECURITY.md), and the site checks in `tools/site-check.tcl` and `tests/site.sh`.
