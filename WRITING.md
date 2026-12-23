# Writing

These rules apply to commit messages, PR bodies, code comments, and docs.

Say what changed and why. Leave out summaries of the work, reflection on it, and statements of its significance.

## Write for a reader who was not there

A title, a message, an issue, or a page must make sense to a person who has not seen the work. This comes before every other rule here. When a short sentence is not clear, write a longer one.

- **A title says what was wrong or what is new, and where.** A person who reads only the title knows what changed.
- **Name a thing as a user knows it.** The name of a function or of a test goes in the body.
- **Do not hide the subject behind a small verb.** Titles that start with Give, Take, Put, Keep, or Let often say nothing. Fix, Add, Remove, Show, and Speed up say more.
- **Before you publish, read the title alone.** If it is a riddle, write it again.

| Not clear | Clear |
|---|---|
| Take a buoy for the Lab test of a changed picture | Fix a Lab test that no longer saw the picture change |
| Give the handle of a gone widget to the next one | Reuse the handles of deleted widgets, so that long runs do not stop |
| Show the press of a tap between two steps | Fix quick taps that a game missed |

## Avoid these constructions

- Reversals: "Pinned, not changed." State the thing and drop the contrast.
- Dramatic negatives: "And ran nothing."
- Aphorisms and figures of speech.
- Fragments for emphasis. Write the full sentence.
- Personified subjects: "The fix buys us."
- Filler verbs: carries, takes, brings, lands, sits. Use has, is, or goes in.
- Editorial asides: "Worth noting."
- Lists of three built for rhythm.
- Human verbs for code. Code does not know, say, want, decide, or refuse. Name the mechanism.

## Voice

Use US English. Use present tense for what the code does and past tense for what it did. Keep sentences short and active, with one idea in each. Do not use em dashes. Do not join two clauses with a semicolon for effect.

## Names

Use one name for one thing. The plan uses these names:

| Name | Meaning |
|---|---|
| widget | One node of the widget tree. Tk calls it a window. |
| toplevel | A widget that has its own platform window. |
| logical pixel | The unit of layout. One logical pixel is `scale` device pixels. |
| scene | The list of quads that one frame draws. |
| backend | The code for one platform: its windows, its input, and its GPU API. |
| the implementer | The agent or person that writes the code of a task. |
| the reviewer | The agent or person that checks the work with `docs/dev/review.md`. |

Do not name an AI model or an AI vendor in the repository.

## Terms

The forms of ztk and ztcl have five names, the same in both projects ([Programs, SDKs, and runtimes](docs/sdks.md)). A program is a file that you run, such as `ztk` or `ztcl`. An SDK is a set of files that a program in another language links: the libraries, their headers, and a pkg-config file. A binding is the code of one language over an SDK. A runtime is a prebuilt program that `ztk bundle` or `ztcl build` puts scripts into. The web build is the WebAssembly files and the JavaScript module. Do not use other words for them, such as kit, toolkit, or package. Tcl uses "kit" for a starkit or a tclkit, so do not use it for an SDK.

The limit of CPU work of ztcl is the compute limit, and it counts compute units. Use these two terms. Do not call the limit a step limit or fuel. `ztk::limit -compute N` sets it.

## Commands in the docs

Each kind of command text has one form on each page of ztcl and of ztk. The two sites follow the same rules. `tools/doc-style.py` checks the rules that a script can check, and the two repositories have the same copy of it. Run it before you push a change of a page:

```sh
python3 -I tools/doc-style.py
```

| Kind | Form |
|---|---|
| A command, a subcommand, or an option in a sentence | Code: `lsearch`, `ztcl::pdf page`, `-nocase`. Do not use bold, italics, or plain text for a name. The bold label of a list item (``- **`exec`**: TEXT``) is the one exception. |
| A link to a command | The name in code as the link text: [`pack`](../reference/pack/). Link the first name of the command in a section. |
| A placeholder | Capitals: LIST, PATTERN, `?-option VALUE?`. In a sentence, write the placeholder in capitals with no code. Do not write `<name>` or `[-option]`. |
| A synopsis | One line for each form: `command subcommand ARG ?OPTIONAL? ?-option VALUE ...?`. An optional part is in `?...?`, and `...` repeats the word before it. |
| The synopsis of a command page | A `tcl` block after the heading `## Synopsis`. The build shows it as the synopsis of the reference, with each placeholder marked. |
| A command in a section of a module page | A heading of one code span with the synopsis: ``### `ztcl::pdf page DOC ?WIDTH HEIGHT?` ``. The anchor comes from the text, so a heading keeps its anchor when only its form changes. |
| A table of options or arguments | The first column is `Option`, `Argument`, or `Name` (for a mix), with each name in code. The last column is `Description`. `Type` and `Default` go between them. |
| A list of subcommands | A table with the columns `Command` (or `Subcommand`) and `Description`. The first cell of a row is the synopsis in code. |
| A command line of the shell | A `sh` block with no prompt. A comment after `#` is allowed. |
| A command line with its output | A `console` block. Each command starts with `$ `, and each other line is output. The prompt is not part of a copy of the text. |
| The result of Tcl code | A comment `;# RESULT` at the end of the line. Several lines of output go in a `text` block after the code. A page of the reference shows a session (`% COMMAND` and the result) from its `example` lines. Do not write `=>`, `->`, or `→`. |
| A note | An alert: `> [!NOTE]` for a fact to know, `> [!WARNING]` for a risk. Do not use `**Note:**` or other labels. |
| A difference from Tcl or Tk | A section `## Differences from Tcl` (or `Tk`) at the end of the page. A page of the reference has its `diff` and `release` lines. |

The pages of the reference come from `tools/refdoc.tcl`, which has these forms. The tables of a reference page use the same column names: `Argument`, `Option`, `Subcommand`, and `Description`.

The names of a group of the sidebar have one form. A page of one command or module has the command name, such as `ztcl::json`. A page of a group of commands has a short name of the same kind, such as `ztcl::device (WebAssembly)`. A guide has a short phrase, such as "Run programs". A large group has parts by topic, each with a small heading.

## Commit messages

Keep the subject under 72 characters. Wrap the body at 72. Give what changed and the one fact a reviewer needs. The last line is `Agent: NAME (ROLE)`, for the agent that made the change. Git adds the owner as the co-author by itself. Add no other attribution trailers, no session links, and no references to ignored paths.

## PR bodies

Do not hard wrap. Put one paragraph on each line.

## Before you publish

Search for these strings. Justify or remove each hit: `—`, `, not `, `nothing`, `would`, `carries`, `takes`, `worth`, `which is`.

## Scope

Do what the task asks. Ask before you fix an adjacent problem.

## Claims

Write only facts that you checked. If you cannot check a fact, say so in the sentence. Give each number with the command that measured it. A number of five or more digits, and a round number such as 1,000, uses commas between groups of three digits (37,413), never spaces.
