-- The canonical JSON writer and the span-keeping parser (design §9.3,
-- §12.3). Golden bytes: these are format version 1.
local H = require("helpers")
local J = require("snipdex.json")

H.eq("plain string", J.string("abc"), '"abc"')
H.eq("quote and backslash", J.string('a"b\\c'), '"a\\"b\\\\c"')
H.eq("newline and tab", J.string("a\nb\tc"), '"a\\nb\\tc"')
H.eq("other controls as lowercase \\u00xx", J.string("\r\1\27\127"), '"\\u000d\\u0001\\u001b\\u007f"')
H.eq("slash is not escaped", J.string("a/b"), '"a/b"')
H.eq("non-ASCII UTF-8 as is", J.string("é∂😀"), '"é∂😀"')
H.eq("integers", { J.integer(0), J.integer(-3), J.integer(1000) }, { "0", "-3", "1000" })
H.ok("a float is refused", not pcall(J.integer, 1.5))
H.eq("an object in the given order", J.object({ { "b", 1 }, { "a", "x" } }), '{"b":1,"a":"x"}')
H.eq("a table's keys by byte order", J.encode({ b = 1, a = { 1, 2 }, ["Z"] = true, ["é"] = J.NULL }),
  '{"Z":true,"a":[1,2],"b":1,"é":null}')
H.ok("byte order, not locale", J.byte_lt("Z", "a") and J.byte_lt("a", "é") and J.byte_lt("ab", "abc"))

local doc = '{ "a" : [1, 2.5, -0, 1e3, "x\\u00e9\\n", true, null, {"k": "v", "k": 2}] , "b": {} }'
local node, err = J.parse(doc)
H.ok("parses", node ~= nil, err and err.msg)
local a = node.members[1].node
H.eq("member order and spans", { node.members[1].key, node.members[2].key, doc:sub(a.s, a.e):sub(1, 3) },
  { "a", "b", "[1," })
H.eq("integers decode as numbers", a.items[1].value, 1)
H.ok("a fraction is a float, kept as written", J.is_float(a.items[2].value) and a.items[2].value.raw == "2.5")
H.ok("an exponent is a float", J.is_float(a.items[4].value) and a.items[4].value.raw == "1e3")
H.eq("escapes decode", a.items[5].value, "xé\n")
H.eq("booleans and null", { a.items[6].value, a.items[7].value == J.NULL }, { true, true })
H.ok("a repeated key is flagged", a.items[8].dup == true)
H.eq("minify keeps strings", J.minify(doc, a), '[1,2.5,-0,1e3,"x\\u00e9\\n",true,null,{"k":"v","k":2}]')
H.eq("floats re-encode as written", J.encode(a.items[2].value), "2.5")

for _, bad in ipairs({ "{", '{"a":}', "[1,]", "01", "1.", "+1", '"\1"', "nul", '{"a":1} x', "{'a':1}", "// c\n{}" }) do
  local n, e = J.parse(bad)
  H.ok("rejects " .. vim.inspect(bad), n == nil and e and e.line and e.col)
end
local _, e = J.parse('{\n  "a": 1,\n  "b": ?\n}')
H.eq("errors carry line and column", { e.line, e.col }, { 3, 8 })
H.done()
