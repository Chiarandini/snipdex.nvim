# Fixture corpus (design §21.2)

Each directory is a plugin (or, `user/`, a user root) built to exercise
specific edge cases. Triggers are prefixed `fx` so they never collide
with real snippets. Copies (`replaces(...)`) join `user/` in Phase 3;
`fx-updatable`'s bare git repository joins in Phase 3 too (L4).

| Fixture | Exercises |
|---|---|
| fx-vscode | multi-prefix entries, a prefix repeated across keys, one file for `all` and a filetype, JSONC, `luasnip` fields (priority 5000, autotrigger, wordTrig), variables and a transformation, whitespace and bracket bodies |
| fx-lua | the `luasnippets/` convention: conditional siblings, a hidden show_condition, regex triggers, autosnippets (one sharing a name), `ms()` with and without `common.name`, loop- and helper-built snippets (one pair with no name or position to tell them apart), explicit priorities, an author-hidden snippet |
| fx-runtime | `ls.add_snippets` from `setup()`: keyless calls, autosnippets, `default_priority = 0`, a tail call, an own `filetype` field, a repeated name |
| fx-manifest | `snippet-collections.json` with `name`, an id-less main entry and a default-off entry |
| fx-updatable | trees v1–v4: original, body changed, key renamed, file removed |
| user | a user root in both layouts (`<ft>.lua` and `<ft>/*.lua`), a conditional `fxiff`, a priority-500 snippet, an `ms()` |
