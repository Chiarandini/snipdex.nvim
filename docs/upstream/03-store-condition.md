# Issue: store a snippet's condition on the snippet

No branch: this changes what a snippet object carries, which is the
maintainer's call. A patch sketch is below for the issue.
Repro: `repro/03-store-condition.lua`.

## Title

Keep `condition` (and a custom `resolveExpandParams`) on the snippet

## Body

`init_snippet_context` compiles `condition` and a user's
`resolveExpandParams` into the generated `resolveExpandParams` and keeps
neither. So there is no way to ask a snippet whether it is conditional
without expanding it, short of reading the closure's upvalues:

```
plain snip.condition = nil; upvalue `condition` of resolveExpandParams = nil
cond  snip.condition = nil; upvalue `condition` of resolveExpandParams = function: 0x…
```

Tools want that answer. Mine (a snippet manager on top of LuaSnip) decides
whether a user's snippet makes a plugin's snippet with the same trigger
unreachable: that holds only when the user's expands unconditionally. It
reads the upvalues today, which breaks the day the closure changes.

Proposal: keep both on the snippet as given.

```lua
-- init_snippet_context
effective_context.condition = context.condition or opts.condition
effective_context.user_resolveExpandParams = context.resolveExpandParams
```

and add both keys to `license_to_nil` in `snippetProxy.lua`, so reading
them on an unexpanded proxy does not parse it.

Happy to send the PR if the names suit you.

## Notes for you

- `condition` is the natural name; the second one is up for discussion
  (it is the user's own `resolveExpandParams`, which the generated one
  wraps).
- snipdex: `state.lua`'s `unconditional` carries `-- UPSTREAM:`.
