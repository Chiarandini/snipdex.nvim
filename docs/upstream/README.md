# Upstream drafts (design §19, Phase 7)

Drafts for LuaSnip, for you to read and decide on. Nothing here has been
posted, pushed or opened. Snipdex never depends on any of it landing:
each workaround in snipdex carries an `-- UPSTREAM:` comment naming the
draft that removes it.

The branches are in `~/git/LuaSnip`, a clone of your fork
(`Chiarandini/LuaSnip`) with `upstream` = `L3MON4D3/LuaSnip`, based on
upstream master `8f449f0`. They are local: opening a PR means pushing a
branch to your fork first.

| # | Draft | Kind | Branch | Removes in snipdex |
|---|---|---|---|---|
| 1 | [ms() and VS Code sources](01-multisnippet-source.md) | PR | `fix/multisnippet-source` | the container-source copy in intake; the JSON line scan |
| 2 | [deleted Lua file](02-from-lua-deleted-file.md) | PR | `fix/from-lua-deleted-file` | the `load_file` guard |
| 3 | [store `condition`](03-store-condition.md) | issue, with a patch sketch | — | reading `resolveExpandParams` upvalues |
| 4 | [#1451](04-pr-1451.md) | rebase + comment | `fix/nested-load-source` (rebased) | — (health links it) |
| 5 | [#458](05-issue-458.md) | comment | — | the intake hook and the wrappers |
| 6 | [TreeWatcher:stop](06-treewatcher-stop.md) | PR (§19 said issue; the fix is one line) | `fix/treewatcher-stop-children` | — |
| 7 | [duplicates born invalidated](07-duplicate-invalidated.md) | issue | — | the flag reset in intake |
| 8 | [saving a symlinked snippet file](08-symlinked-file-write.md) | issue (new: not in §19) | — | the BufWritePost bridge (S65) |

## How each was checked

- Every draft names a script in `repro/`, run as
  `LUASNIP=~/git/LuaSnip nvim --headless --clean -l docs/upstream/repro/<n>.lua`
  with the clone checked out at upstream master (shows the bug) and at the
  branch (shows it gone), on Neovim 0.12.6.
- The PR branches add tests in LuaSnip's own style
  (`tests/integration/*_spec.lua`). LuaSnip's suite was **not** run
  locally: `make test` builds Neovim master, 0.9 and 0.12 from source.
  Its CI would run them on the PR; or run `make test` once before opening.
- Each branch is formatted with stylua (Mason's), as LuaSnip's CI checks.

## What needs your say

- Opening any PR or issue (your account, your words: edit freely).
- #1451: the rebased branch replaces the one on your fork only with a
  force-push.
- Your memory notes say the LuaSnip PR convention you used is a
  `fix: ...` title, one commit, a body that walks through the code path,
  and no attribution line; the branches follow it.
