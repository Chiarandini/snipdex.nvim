# snipdex.nvim

Manage LuaSnip snippets from every source — your own files, a
distribution's curated sets, and plugins such as friendly-snippets — with
durable names, portable on/off choices, and copies of a plugin's snippets
that say when the original changes.

**Status: under construction, not usable yet.** The design is specified in
NoetherVim's `docs/design/snippets.md`; this repository is being built
from it in phases.

## Tests

```sh
bash tests/deps.sh   # fetch pinned test dependencies (friendly-snippets)
bash tests/run.sh    # every spec; or name one: bash tests/run.sh spikes/s12_load_file_guard_spec.lua
```

The runner finds LuaSnip and blink.cmp in `~/.local/share/{nvim,noethervim}/lazy`;
set `LUASNIP_DIR` / `BLINK_DIR` to override. Each spec runs in its own
headless Neovim with throwaway XDG directories.
