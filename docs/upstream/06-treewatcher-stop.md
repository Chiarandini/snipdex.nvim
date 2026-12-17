# PR: TreeWatcher:stop() stops the watchers of subdirectories

Branch `fix/treewatcher-stop-children` (commit `0827f97`), one commit.
Repro: `repro/06-treewatcher-stop.lua`. The design (§19) planned an
issue; the fix is one word, so a PR is less work for the maintainer.

## Title

fix(fs_watchers): stop() stops the watchers of subdirectories too

## Body

`TreeWatcher:stop` iterates `self.dir_watchers` with `ipairs`, but the
table is keyed by relative path, so the loop never runs: the watcher of
every subdirectory keeps running after its tree is stopped. A file
written in `<root>/<ft>/` after `ls.cleanup()` (which stops the Lua
loader's watchers through `Collection:stop`) still reaches the stopped
collection's callbacks.

```
master:      reported after stop(): new markdown/b.lua
this branch: reported after stop(): nothing
```

Iterate with `pairs`. `tests/integration/fs_watchers_spec.lua` (new)
writes a file into a subdirectory after `stop()` and expects nothing
reported.

## Notes for you

- Shown with the libuv provider (the autocommand provider does not see
  files written outside Neovim).
- snipdex has no workaround for this; it re-registers after cleanup.
