# PR: from_lua skips a registered file that no longer exists

Branch `fix/from-lua-deleted-file` (commit `f8210f4`), one commit.
Repro: `repro/02-from-lua-deleted-file.lua` (design G14).

## Title

fix(from_lua): skip a registered file that no longer exists

## Body

A Lua collection lists its files when it is registered (`lazy_load`) and
loads each when its filetype is first used. With the default
autocommand-provider, a file deleted outside of Neovim in between (a
`git checkout`, a sync, a dotfiles manager) is still listed, and
`Collection:load_file` raises from `_luasnip_load_file`:

```
from_lua.lua:103: Failed to load /…/markdown.lua
```

The error surfaces in whatever triggered the load: a FileType
autocommand, or an expansion.

`load_file` now skips a path that does not exist, with a warning in the
log. It still records the path in `loaded_path_ft`, so the file is loaded
if it comes back. `vim.uv or vim.loop`, for 0.9.

`tests/integration/loaders_spec.lua`: registers a root, deletes one of its
files, sets that filetype, and expects no error and the other file's
snippets loaded.

## Notes for you

- A syntax error in a snippet file raises the same way. That is arguably
  wanted (you should see it), but it is raised inside an autocommand;
  snipdex catches it per file and reports it once (S77). Not part of this
  PR; worth a sentence if the maintainer asks.
- snipdex: the `load_file` guard in `intake.lua` carries `-- UPSTREAM:`.
