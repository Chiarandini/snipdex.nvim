-- The snipdex1 hash scheme (design §12.3): the normalised text and golden
-- hashes, pinned as format version 1.
local H = require("helpers")
local X = require("snipdex.hash")

-- The normalisations, one by one.
local base = X.lua_text('s({ trig = "x", name = "y" }, { t("a\\\\b") })')
H.eq("tokens joined by single spaces, strings as canonical JSON", base,
  's ( { trig = "x" , name = "y" } , { t ( "a\\\\b" ) } )')
H.eq("quotes and spacing do not matter", X.lua_text("s({trig='x',name='y'},{t('a\\\\b')})"), base)
H.eq("comments do not matter", X.lua_text('s({ trig = "x", -- c\n name = "y" --[[ long ]] }, { t("a\\\\b") })'), base)
H.eq("a trailing comma does not matter", X.lua_text('s({ trig = "x", name = "y", }, { t("a\\\\b"), })'), base)
H.eq("a ; table separator is a comma", X.lua_text('s({ trig = "x"; name = "y" }, { t("a\\\\b") })'), base)
H.eq("call without parentheses: f\"s\" and f{...}", X.lua_text("s({ trig = 'x', name = 'y' }, { t 'a\\\\b' })"), base)
H.eq("f{...}", X.lua_text('f{ a = 1 }'), X.lua_text('f({ a = 1 })'))
H.eq("long strings, their first newline dropped", X.lua_text('t([[\nab]])'), X.lua_text('t("ab")'))
H.eq("escapes decode: \\ddd \\x \\u{} \\z", X.lua_text('t("\\65\\x42\\u{43}\\z   D")'), X.lua_text('t("ABCD")'))
H.eq("a long string's CRLF is \\n", X.lua_text('t([==[a\r\nb]==])'), X.lua_text('t("a\\nb")'))
H.eq("numbers stay as written", X.lua_text("f(1.50, 0x1F, 1e+3)"), "f ( 1.50 , 0x1F , 1e+3 )")
H.ok("a ; inside a function body is not a separator",
  X.lua_text('f({ g = function() a(); b() end })'):find("a ( ) ; b", 1, true) ~= nil)
H.ok("but a real change does", X.lua_text('t("a")') ~= X.lua_text('t("b")'))

-- Golden hashes (format version 1).
H.eq("golden: a Lua call", X.lua('s({ trig = "fxup" }, { t("one") })'),
  "snipdex1:sha256:9fd4154dc7ffb14b0128271f980a387155444616a9dfdc5d1a8d4ac2794c0983")
H.eq("golden: a JSON entry's canonical text",
  X.json_text({ prefix = "fxh", body = "# ${0}" }), '{"body":["# ${0}"],"prefix":["fxh"]}')
H.eq("golden: body arrays and strings alike", X.json_text({ prefix = { "a" }, body = { "x", "y" } }),
  X.json_text({ prefix = "a", body = "x\ny" }))
H.eq("golden: description and luasnip fields", X.json_text({ prefix = "p", body = "b", description = "d",
  luasnip = { priority = 5000, autotrigger = true } }),
  '{"body":["b"],"description":"d","luasnip":{"autotrigger":true,"priority":5000},"prefix":["p"]}')
H.eq("golden: a JSON entry's hash", X.json({ prefix = "fxh", body = "# ${0}" }),
  "snipdex1:sha256:9bb395d41ba6a786f8e02cbec93e98354af4d5b7f5817d21c6a30276a67cd3ca")
H.eq("an unknown tag has no scheme", { X.scheme("snipdex2:sha256:ab"), X.scheme("snipdex1:sha256:ab") }, { nil, "snipdex1" })
H.done()
