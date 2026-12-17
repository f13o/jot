# jots

Plural for *jot*.

Jot fast, tidy up later.

## Install

```text
go install github.com/f13o/jots/cmd/jots@latest
```

## Take notes

```text
jots new [flags] title 
```

- `title` -- becomes the filename and `{{title}}` in the template (default: template
  name)
- `-d path` -- where to write the file (default: `./jots/`)
- `-t name` -- template to use (default: `default`)

### Examples

```text
jots new                            # ./jots/default.md
jots new meeting                    # ./jots/meeting.md
jots new file with long title       # ./jots/file-with-long-title.md
jots new -d ~/notes meeting         # ~/notes/meeting.md
jots new -t standup retro           # ./jots/retro.md using standup template
```

If the file already exists, a counter is appended: `meeting-2.md`, `meeting-3.md`.
The output directory is created if it does not exist. Run `jots new` from the project
root to keep its notes together; the command does not search for a project root.

### Jot faster with an alias

```text
alias jot="jots new"
```

## Tidy up: Jots Index

Every document you crate with jot is mapped into the Jot Index (`~/.jots/index.json`) so
you can find later and tidy up as you need:

```text
jots ls             # list indexed notes

jots add            # index an existing note
jots mv             # move/rename a note
jots prune          # remove stale entries from the index
```

Filter indexed notes by project root or frontmatter tags:

```text
jots ls -p .                         # current Git project
jots ls -p afp,iam                   # either project
jots ls -t learning,specs           # either tag
jots ls -p afp,iam -t learning,specs # either project and either tag
```

Without a filter, `jots ls` includes every indexed note. Outside a Git repository,
the note's parent directory is its project root. Tags use a comma-separated
frontmatter value, such as `tags: learning, specs`. Each tag must contain letters,
numbers, spaces, `_`, or `-`; empty and duplicate tags are invalid. Spaces are
accepted, but `jots` suggests replacing them with `_`. Searches refresh changed
frontmatter in the index automatically, so no sync command is needed after editing
an indexed note.

Use `jots mv <src> <dst>` as normal `mv` UNIX command to keep the index aware.

To promote a note into a project document, move it out of `jots/` with `jots mv`,
for example `jots mv jots/meeting.md docs/meeting.md`. The destination directory
must already exist. The index follows the moved file, and the file can then be
tracked by Git according to the project's ignore rules. Choose a destination
filename that does not already exist; `jots mv` can replace an existing file.

In case you forget to use `jots mv` and moved a file with the UNIX command, you can
always re-add them with `jots add` and then `jots prune` to remove stales from the
index.

## Templates

Templates live in `~/.jots/templates/`. A default template is created automatically on
first run.

Every new jot can leverage on the basic templating that runs at jot creation.

A template that defines the following variables will have them auto-filled wherever they
appear in the document, both frontmatter and body:

| Variable       | Example                        |
| -------------- | ------------------------------ |
| `{{date}}`     | `2026-03-14`                   |
| `{{datetime}}` | `2026-03-14 10:23:45`          |
| `{{project}}`  | `ws/p/jot` (cwd relative to ~) |
| `{{title}}`    | `meeting`                      |

## Editor

Uses `$EDITOR`, falls back to `$VISUAL`.

## Tooling

With [mise](https://mise.jdx.dev/) installed, run `mise install` to install the Go
version declared in `go.mod`, then use:

```text
mise go:build
mise go:install
mise go:test
mise swift:build
mise swift:run
```

`mise go:build` writes the CLI to `.build/jots`.
`mise go:install` builds it and copies it to `~/go/bin/jots`.

The viewer tasks require macOS and full Xcode. They use `/Applications/Xcode.app`
by default; set `DEVELOPER_DIR` if Xcode is installed elsewhere.

## macOS viewer

Run the read-only SwiftUI viewer with `cd viewer && swift run JotsViewer` (macOS 14 or
newer). It shows existing files from `~/.jots/index.json` grouped by project and renders
the selected Markdown note. Use **Recargar** to pick up changes to the index.
