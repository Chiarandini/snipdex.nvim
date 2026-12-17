# Issue: saving a snippet file through a per-file symlink does not reload it

Not in the design's §19 list: found in Phase 3 (S65) and worked around in
snipdex; drafted here so it can go upstream with the rest.
Repro: `repro/08-symlinked-file-write.lua`.

## Title

Lua snippet file that is a symlink inside the root does not reload on save (autocommand provider)

## Body

Dotfiles managers such as GNU stow (without folding) link files, not
directories: `~/.config/nvim/LuaSnip/all.lua -> ~/dotfiles/…/all.lua`.
Editing that file in Neovim and saving does not reload its snippets with
the default autocommand provider:

```
before: one$0
after saving through the link: one$0      (expected: two$0)
```

The BufWritePost handler resolves `<afile>` with `Path.normalize`, which
follows the symlink to a path outside the root
(`fs_watchers.lua:65-97`); each tree watcher then compares that path with
its root and ignores it. The libuv provider catches the change on the
target only sometimes (macOS).

Suggestion: notify the watchers with both spellings of the written file,
the resolved one and the absolute path as written (inside the root), and
let each watcher take whichever lies under it.

## Notes for you

- snipdex works around it by calling `fs_watchers.write_notify` with the
  path inside the root on BufWritePost (`init.lua`, `-- UPSTREAM:`).
