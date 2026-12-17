# PR: ms() snippets and VS Code entries get their source

Branch `fix/multisnippet-source` (commit `bd7994e`), one commit.
Repro: `repro/01-multisnippet-source.lua`.

## Title

fix(source): ms() snippets and VS Code entries get their source

## Body

With `loaders_store_source = true`, `ls.snippet_source.get()` returns nil
for every snippet of a multisnippet, and only a file (no line) for a VS
Code entry. `snip_location` then can't jump to them, and anything built on
sources (a snippet browser, a "where is this defined") sees gaps.

Three causes:

1. `ms()` builds its snippet with `_S`, not `S`, so nothing records where
   it is defined. It now records the loaded file's frame on the
   multisnippet, the way `S` does on a snippet.
2. The VS Code loader sets `_source` on the multisnippet it builds for an
   entry with several prefixes, but `add_snippets` reads `_source` from
   what `retrieve_all()` returns: the virtual snippets, which have none.
   They now take the source of their multisnippet (or of the addable a
   duplicate stands for).
3. A VS Code entry's source has no line, because decoding the JSON drops
   positions. The loader now finds the line each top-level key starts on
   (strings, `//` and `/* */` comments and nesting are all a snippet file
   needs), and only when sources are stored.

Before and after, for a Lua file with `s("plain")` and
`ms({ "msa", "msb" })`, and a JSON file with `"One"` (one prefix) and
`"Two"` (prefixes `vsa`, `vsb`):

```
                master             this branch
plain           all.lua:2          all.lua:2
msa, msb        no source          all.lua:3
vsone           all.json:nil       all.json:2
vsa, vsb        no source          all.json:3
```

`tests/integration/source_spec.lua` gains a test for each loader, with
data in `tests/data/lua-snippets/multisnippet-source` and
`tests/data/vscode-snippets-source`.

`snip_location` still finds a JSON entry by name with treesitter; with the
line recorded, it could fall back to `source.line` when the JSON parser is
missing. Left out to keep this to sources.

## Notes for you

- Verified with the repro on 0.12.6; LuaSnip's suite not run locally.
- snipdex: `intake.lua` (container source to children) and `init.lua`
  (`json_line`) carry `-- UPSTREAM:` for this.
