-- L1: snipdex.jsonc
local H = require("helpers")
local J = require("snipdex.jsonc")
H.eq("comments and trailing commas", J.decode('// c\n{ /* b */ "a": [1, 2,], }'), { a = { 1, 2 } })
H.eq("strings are never touched", J.decode('{ "a": "x, } // not a comment /* nor this */" }'),
  { a = "x, } // not a comment /* nor this */" })
H.eq("an escaped quote inside a string", J.decode('{ "a": "say \\"hi\\", }" }'), { a = 'say "hi", }' })
local _, err = J.decode("{ nope")
H.ok("malformed returns an error", err ~= nil)
local text = '// lead\n{\n  /* two\n lines */ "A": {},\n  "B": { "c": 1 },\n  "C\\u0041": 2\n}\n'
local lines = J.key_lines(text)
H.eq("key A on line 4", lines.A, { 4 })
H.eq("key B on line 5", lines.B, { 5 })
H.eq("an escaped key decoded", lines.CA, { 6 })
H.eq("nested keys are not top level", lines.c, nil)
H.done()
