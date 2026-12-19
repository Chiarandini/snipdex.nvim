# snipdex.nvim

Every LuaSnip snippet, from every source — your own files, a distribution's
curated sets, and plugins such as friendly-snippets — with durable names,
on/off choices kept in one file that travels with your config, and copies
of a plugin's snippets that say when the original changes.

**Status: pre-release.** It is NoetherVim's snippet manager, and is used
through a host that gives it a picker. A stand-alone `:Snipdex` and the
vim.pack port come before the first release; the stored formats (the
policy file, a copy's link, the manifest) are frozen at version 1 then.

## What it does

- **Finds every collection**: your `LuaSnip/` folder, each plugin's
  snippets (a `package.json`, a `luasnippets/` folder, or a
  `snippet-collections.json` manifest), and snippets plugins add from code.
- **Names every snippet** by its collection, file and name, so a choice
  about it survives restarts, machines and plugin updates.
- **Switches without removing.** Off means not offered and no match on
  Tab; nothing leaves LuaSnip, so a choice applies at once and can be
  undone.
- **Keeps choices in `snippet-policy.json`**, one line per choice, beside
  your config, merged on every write.
- **Puts your snippets first on Tab** (yours, then curated, then plugins',
  whatever a plugin's priority), and keeps a snippet that can never win
  out of the completion menu.
- **Copies**: a plugin's snippet copied into your root replaces the
  original, and records its hash, so an update to the original is noticed.

## For plugin authors

Ship a `snippet-collections.json` to name your collections, label them, or
ship one off by default. See `:help snipdex-manifest`.

## For hosts

`require("snipdex").setup({...})` at startup,
`require("snipdex").attach()` in LuaSnip's config, then the API in
`:help snipdex-api`: collections and snippets in a context, `set` to
switch, copies, health data, and `SnipdexNotice` events to render.

## Tests

```sh
bash tests/deps.sh   # fetch pinned test dependencies (friendly-snippets)
bash tests/run.sh    # every spec; or name one: bash tests/run.sh spikes/s12_load_file_guard_spec.lua
```

The runner finds LuaSnip and blink.cmp in `~/.local/share/{nvim,noethervim}/lazy`;
set `LUASNIP_DIR` / `BLINK_DIR` to override. Each spec runs in its own
headless Neovim with throwaway XDG directories. NoetherVim's live harness
(`tests/snippets_live.sh` there) drives snipdex in a real terminal.

## Upstream

`docs/upstream/` holds drafts for LuaSnip that would remove snipdex's
workarounds; each workaround in the code carries an `-- UPSTREAM:` comment.

## License

MIT.
