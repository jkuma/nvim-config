# nvim-config

A Neovim IDE configuration for Go, Rust and TypeScript: `Space` leader, language servers installed on demand, Treesitter highlighting, fuzzy search and format on save.

## Installation

```sh
git clone https://github.com/jkuma/nvim-config.git ~/Projects/nvim-config
~/Projects/nvim-config/install.sh
nvim
```

`install.sh` symlinks the repo to `~/.config/nvim` (an existing config is kept as `.bak`), so changes made to the config land directly in the repo.

The first launch installs the plugins, language servers, formatters and Treesitter parsers. Plugin versions are pinned in `lazy-lock.json`; `:Lazy update` moves them forward and rewrites the lock file.

## Requirements

- Neovim ≥ 0.13, git, curl, unzip, make and a C compiler
- [tree-sitter CLI](https://github.com/tree-sitter/tree-sitter) to build parsers
- [ripgrep](https://github.com/BurntSushi/ripgrep) and [fd](https://github.com/sharkdp/fd) for search
- [tig](https://jonas.github.io/tig/) to open commits
- [mergiraf](https://codeberg.org/mergiraf/mergiraf) (optional) to resolve merge conflicts along the code syntax
- npm for the TypeScript tooling
- Go, and Rust with `rustfmt`, `clippy` and the standard library sources
- A [Nerd Font](https://www.nerdfonts.com/) selected in the terminal
- Clipboard: `wl-copy` or `xclip`

On Arch Linux:

```sh
sudo pacman -S --needed neovim tree-sitter-cli ripgrep fd tig mergiraf npm go rust rust-src ttf-jetbrains-mono-nerd
```

## Layout

| Path | Content |
|---|---|
| `init.lua` | Leader key, loads the modules below |
| `lua/config/` | Options, key bindings, autocommands, plugin manager bootstrap, filters shared by the searches |
| `lua/plugins/` | One file per area: `ui`, `editor`, `search`, `git`, `merge`, `treesitter`, `lsp`, `completion`, `format` |
| `after/ftplugin/` | Per-language settings |

## Languages

| Language | Server | Format on save |
|---|---|---|
| Go | gopls (staticcheck) | goimports |
| Rust | rust-analyzer (clippy) | rustfmt |
| TypeScript, JavaScript | vtsls, eslint | prettierd when the project has a prettier config, else the language server |
| Lua | lua_ls | stylua |
| Helm charts | helm_ls (helm lint, Kubernetes schema checks, values completion) | none |
| GraphQL | graphql-lsp, in gqlgen projects (schema files listed in `gqlgen.yml`) | none |
| Protobuf | buf (go to definition, compile errors; the `buf lint` rules are not shown) | none |
| GitHub Actions workflows | gh-actions-language-server (keys, `${{ }}` expressions, documentation on hover) | prettierd when the project has a prettier config |
| Bazel (`BUILD.bazel`, `.bzl`) | none, syntax highlighting only | none |

The GraphQL server depends on the schema being valid: a reference to an unknown type turns it off until fixed, while a rule violation (such as a deprecated field implementing a non-deprecated interface field) only stops query validation.

In Helm templates, `%` jumps between the start of a block (`if`, `with`, `range`) and its `end`, the current block is highlighted, and on a line using `indent` / `nindent` the indentation it produces is marked with dots.

## Key bindings

The leader is `Space`: press it and wait for a menu of every binding.

Searches open in a large popup with the code preview on top and the results and prompt below (the list alone when the window is under 40 lines high); `Ctrl-u` / `Ctrl-d` scroll the preview. Above the code, the preview of a match (grep, references, symbols, diagnostics) shows the line of the function or method it is in.

### Moving around

Open files are shown as tabs at the top: `Shift-h` / `Shift-l` go to the previous / next one, `Space q` closes the current one and keeps the window layout (it asks first when the file has unsaved changes). A file changed on disk reloads by itself; when it has unsaved changes, they are kept and a warning says so (`:e!` loads the file from disk).

`]d` / `[d` next / previous diagnostic, `]h` / `[h` hunk, `]q` / `[q` quickfix item. `jk` leaves Insert mode. `Space u` shows the undo tree, to go back to any earlier state of the file (`q` closes).

Folds follow the code (functions, blocks), all open when a file opens: `za` toggles the one under the cursor, `zM` / `zR` close / open them all. Files over 1 MB, generated ones mostly, have none.

Multiple cursors are built in: `Q` adds or removes a cursor, `zq*` puts one on every match of the word under the cursor, `Q` on a Visual selection one on each line. Every edit then happens at each cursor, and `u` undoes them all at once. `Esc` clears the cursors, `gQ` brings them back.

### Search

| Binding | Action |
|---|---|
| `-` | File explorer on the current directory (edit names, then `:w`; `q` closes) |
| `Space e` | File tree on the left, opened on the current file; names of changed files and of the folders holding them are coloured by git status (`q` closes) |
| `Space Space` | Find files |
| `Space f g` / `f w` | Grep the project (from the file tree, only the folder under the cursor) / the word under the cursor |
| `Space f b` / `f o` | Open buffers, the previous one first (`Space f b` then `Enter` goes back to it) / recent files of the current project |
| `Space f c` | Files changed since the last commit (`~` modified, `+` added, `-` deleted, `?` untracked), their diff in the preview; `Tab` stages or unstages the file |
| `Space f d` / `f h` / `f k` | Diagnostics / help / key bindings |
| `Space f p` / `Space f l` | Searches of the session, newest first / the last one, reopened with their text and results |
| `Alt-t` (in files, grep, `Space f w`, `grr`, `gri`, `gW`) | Hide or show test files, mocks and generated code (`.pb.go`, `generated.go`, `_gen.go`); they are shown when the list opens, the results title tells when they are hidden. After `Ctrl-Space` in grep (filter the results), hidden ones cannot come back |
| `Alt-c` (in a search) | Cycle case: smart / sensitive / ignore, shown in the results title; in grep it runs the search again, with the case in the search title |
| `Ctrl-↑` / `Ctrl-↓` (in a search) | Previous / next query, kept across sessions |
| `Space r` (in Visual mode) | Replace the selection everywhere in the file (whole lines only with `V`): type the new text, taken as is, or `Ctrl-R 0` to paste the last yank with its line breaks, then `Enter` |
| `Space R` (in Visual mode) | Same, with the last yank as the new text |
| `Space f r` | Replace across the project: type the exact text to find (case sensitive), `Tab`, then the new text; each match shows its old and new line in the preview. `Enter` replaces the selected match and moves to the next, `Ctrl-a` replaces all, `Shift-Tab` goes back to the search. Files hidden with `Alt-t` while searching are left out of the replacement. Files are saved (unsaved ones first) and `u` undoes in each file. From a Visual selection it searches the selection; from the file tree, only the folder under the cursor |
| `Space p` / `Space P` | Pick a copied or deleted block from the history, its content previewed on top, and paste it after / before the cursor |

### Code

| Binding | Action |
|---|---|
| `K` | Hover documentation |
| `gd` / `gD` | Definition / declaration |
| `grr` / `gri` / `grt` | References / implementations / type definition |
| `gO` / `gW` | Document / workspace symbols |
| `grn` | Rename |
| `gra` | Code actions, also on a Visual selection |
| `Ctrl-w d` | Diagnostic of the current line |
| `Space c f` | Format |
| `Space c R` | Restart the language servers of the current file |
| `Space t f` / `t h` | Toggle format on save / inlay hints |
| `Space t c` | Colour theme picker with live preview: tokyonight (night, storm, moon, day) and onedark; the choice is kept across sessions |
| `Space t b` | Switch between dark and light background, also kept |

### Completion

| Binding | Action |
|---|---|
| `↓` / `↑` or `Ctrl-n` / `Ctrl-p` | Next / previous item |
| `Tab` | Accept the highlighted item, else jump to the next snippet field |
| `Shift-Tab` | Previous snippet field |
| `Ctrl-Space` / `Ctrl-e` | Open / close the menu |

### Git and windows

| Binding | Action |
|---|---|
| `Space g p` / `g s` / `g r` | Preview / stage / reset hunk; in Visual mode, `g s` / `g r` stage / reset the selected lines only |
| `Space g q` | Every change of the repository not yet staged, new files included, hunk by hunk in the quickfix list |
| `ih` (after an operator or in Visual mode) | The hunk under the cursor, as in `vih` or `dih` |
| `Space g i` | Previous version of the hunk under the cursor shown in place, above the new lines, changed words highlighted; it goes away when the cursor moves |
| `Space g b` | Blame of the file in a side column: commit, author, date and message for each block of lines (`t` opens the commit in tig, `Enter` lists the other actions, `q` closes) |
| `Space g B` / `g d` | Blame the current line / diff file against the index (`q` closes the diff and keeps the file) |
| `Space g t` / `g l` / `g g` | Commit of the current line / history of the file / status of the repository, in tig (`q` closes) |
| `Ctrl-h/j/k/l` | Move between windows |
| `Space w` | Save |
| `Space q` / `Space Q` | Close the current file (its tab) and keep the window layout / quit Neovim, asking what to do with unsaved files. Tool windows (file tree and explorer, blame, diff, help, quickfix, undo tree) close with `q`; `Ctrl-w c` closes a split window |

### Merge conflicts

In a file with conflict markers, each side of a conflict is coloured and labelled with its branch (`ours · HEAD`, `theirs · feature`), the keys to resolve it are recalled on its separator line, and the words that differ between the two sides are underlined.

| Binding | Action |
|---|---|
| `Space m m` | On a conflicted file, a three-way view in a new tab: your version on the left, the file to resolve in the middle, the incoming version on the right; `q` closes it, so does `Space m m` again. Elsewhere (file explorer, another file), the list of conflicted files with their number of conflicts and a preview of the first one; `Enter` opens its three-way view. A file that only one side has (deleted or added on one side) opens in the view too, the side without it left empty; the title of each side tells whether its key (`Space m o` / `Space m t`) keeps or deletes the file, and the choice is staged. The title of each side shows the last commit that changed the file there, the title of the middle the conflict under the cursor (`conflict 2/5`). Once a file has no conflict left, closing its view saves it, marks it as resolved (`git add`) and brings the list back on the remaining files; a `=======` or `|||||||` line left in it asks first |
| `Space m o` / `m t` / `m b` / `m n` | Keep your side / the incoming side / both / none for the conflict under the cursor (from any pane of the three-way view). On a file only one side has, `m o` / `m t` keeps it or deletes it like that side, stages the choice and goes on to the remaining conflicted files |
| `Space m O` / `m T` | Take your whole file / the incoming whole file, as that side has it: the changes of the other side are left out, even those merged without conflict (like `git checkout --ours` / `--theirs`). A file that cannot be merged line by line (binary file, link, merging turned off) is listed as `pick a side`: these keys copy that side as is, stage it and go on to the remaining conflicted files. A submodule in conflict is only listed, to resolve with git |
| `Space m j` / `m k` | Next / previous conflict |
| `Space m a` | With mergiraf installed and no conflict of the file resolved yet, first merge the whole file along the syntax of its language (imports, fields, functions...); its result is kept only when every conflict is resolved, and is worth comparing with both sides before staging. Otherwise, resolve what can be resolved in the file's conflicts: identical sides, a side left unchanged, changes on different lines; where only some lines clash, the other changes are applied and the conflict shrinks to those lines. A summary tells how many conflicts were resolved and reduced |

Each action is a single step for `u`. A file resolved outside the three-way view stays listed as `resolved, to stage` until it is staged, for instance by opening its view and closing it. Once every file is staged, build and test before committing: changes merged without any conflict can still break each other.
