# Issue: duplicates of an invalidated cached snippet are hidden but still expand

Repro: `repro/07-duplicate-invalidated.lua`.

## Title

After `ls.cleanup()`, a reloaded snippet can be invalidated and hidden yet expand on Tab

## Body

`duplicate_expandable` copies `invalidated` and `hidden` from the snippet
it duplicates (`nodes/duplicate.lua:44-53`). The loaders cache a file's
snippets and hand out duplicates of them on later loads; after
`ls.cleanup()` invalidates the cached originals, the next load of that
file adds duplicates born `invalidated = true, hidden = true`. Yet
`DupExpandable:matches` calls `Snippet.matches` on the original
(`duplicate.lua:19-25`), bypassing the `no_match` that `invalidate()`
installs, so the duplicate still matches.

Repro: a VS Code collection loaded twice (a plugin calls the loader and a
config calls it again, which happens), then `ls.cleanup()` and one more
load:

```
registered twice: listed 2 - expands (invalidated=false, hidden=false)
after cleanup and a new load: listed 1 - expands (invalidated=true, hidden=true)
```

So the snippet Tab expands is one LuaSnip considers dead: hidden from
completion menus (they skip `hidden`), dropped by the next
`clean_invalidated`, and different from the one `get_snippets` lists.

Two ways out, either fine by me:

- a duplicate is made to be added, so it starts alive:
  `invalidated = false`, with `hidden` from the original's own setting
  (which `invalidate()` overwrites today, so it would need keeping); or
- `ls.cleanup()` also clears the loaders' snippet cache, so no later load
  duplicates an invalidated original.

## Notes for you

- snipdex resets the flags on such a duplicate when it is added
  (`intake.lua`, `-- UPSTREAM:`), restoring `hidden` from its own record
  of the original's value.
