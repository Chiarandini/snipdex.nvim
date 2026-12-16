-- The policy file's encoding and compatibility (design §9.3, §9.7):
-- F-ENC and F-COMPAT's file-level half, with golden bytes.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local P = require("snipdex.policy")
local dir = T.root .. "/tests/unit/policy"
local function read(p)
  local fd = assert(io.open(p, "rb"))
  local t = fd:read("*a")
  fd:close()
  return t
end

local messy = read(dir .. "/messy.json")
local expected = read(dir .. "/expected.json")
local doc = P.decode(messy)
H.eq("a messy file decodes", doc.status, "ok")
H.eq("valid records", #doc.records, 12)
H.eq("invalid records are kept", #doc.invalid, 9)
local reasons = {}
for _, r in ipairs(doc.invalid) do reasons[#reasons + 1] = r.reason end
table.sort(reasons)
H.eq("each invalid record has its reason", reasons, {
  "bad name", "bad name", "bad name", "bad nth", "ft all is written as no ft",
  "kind is for tier and collection records", "not an object", "state must be on or off", "unknown field except",
})
H.eq("F-ENC: the rewrite is the golden bytes", P.encode(doc), expected)
H.eq("F-ENC: and a rewrite of that is byte-identical", P.encode(P.decode(expected)), expected)
H.eq("F-ENC: a file with no version is damaged", P.decode('{"records": []}').status, "damaged")
H.eq("an empty document", P.encode({}), '{\n  "version": 1,\n  "migrated": [],\n  "records": []\n}\n')

-- F-COMPAT, file level.
H.eq("a later version reads as newer", P.decode('{"version": 2, "records": [{"collection":"x","state":"off"}]}').status,
  "newer")
local widened = P.decode('{"version":1,"records":[{"collection":"x","state":"off","except":"tex"},{"collection":"x","state":"maybe"}]}')
H.ok("a record with an unknown field or state is invalid, not widened", #widened.records == 0 and #widened.invalid == 2)

-- Damage, with line and column; conflict markers named.
local d = P.decode('{\n  "version": 1,\n  "records": [\n{"collection":"x" "state":"off"}\n  ]\n}\n')
H.ok("a parse error is damage with line and column", d.status == "damaged" and d.err.line == 4 and d.err.col > 1,
  vim.inspect(d.err))
local c = P.decode('{\n  "version": 1,\n<<<<<<< HEAD\n  "records": []\n=======\n  "records": [{"collection":"x","state":"off"}]\n>>>>>>> other\n}\n')
H.ok("merge-conflict markers are named", c.status == "damaged" and c.conflict and c.err.line == 3)

-- Validation details.
local function valid(t) return P.validate(t) ~= nil end
H.ok("entry by name", valid({ collection = "c", file = "f.lua", name = "n", state = "off" }))
H.ok("runtime entry", valid({ collection = "c", name = "n", state = "off" }))
H.ok("a position", valid({ collection = "c", file = "f.lua", trigger = "t", nth = 1, state = "on" }))
H.ok("a gate", valid({ collection = "c", kind = "auto", state = "on" }) and valid({ tier = "plugin", kind = "auto", state = "off" }))
H.ok("trigger without nth", not valid({ collection = "c", file = "f", trigger = "t", state = "on" }))
H.ok("nth zero", not valid({ collection = "c", file = "f", trigger = "t", nth = 0, state = "on" }))
H.ok("both tier and collection", not valid({ tier = "plugin", collection = "c", state = "on" }))
H.ok("kind on an entry", not valid({ collection = "c", name = "n", kind = "auto", state = "on" }))
H.ok("a hint without a file", not valid({ collection = "c", name = "n", hint = { trigger = "t", nth = 1 }, state = "on" }))
H.ok("a backslash file", not valid({ collection = "c", file = "a\\b.lua", state = "on" }))
H.eq("levels", { P.validate({ tier = "user", state = "on" }).level, P.validate({ collection = "c", state = "on" }).level,
  P.validate({ collection = "c", file = "f", state = "on" }).level, P.validate({ collection = "c", name = "n", state = "on" }).level },
  { 1, 2, 3, 4 })

-- Review fixes (2026-12-15).
local dup = P.decode('{"version":1,"records":[{"collection":"a","file":"x.lua","name":"n","hint":{"trigger":"t","trigger":"u","nth":1},"state":"on"}]}')
H.eq("F4: a field given twice inside hint makes the record invalid, kept as written", { #dup.records, #dup.invalid,
  dup.invalid[1] and dup.invalid[1].raw }, { 0, 1, '{"collection":"a","file":"x.lua","name":"n","hint":{"trigger":"t","trigger":"u","nth":1},"state":"on"}' })
local keys = P.decode([[{"version":1,"records":[],"zz\u00e9":{"a" : 1},"a\/b":2}]])
local written = P.encode(keys)
H.ok("F5: unknown top-level keys are kept as written", written:find([["zz\u00e9": {"a":1}]], 1, true) ~= nil
  and written:find([["a\/b": 2]], 1, true) ~= nil, written)

-- Files: write through a symlink, atomically; the last good copy.
local real_dir = T.tmp .. "/dotfiles"
vim.fn.mkdir(real_dir, "p")
local cfg = T.tmp .. "/config"
vim.fn.mkdir(cfg, "p")
vim.fn.writefile({ "{", '  "version": 1,', '  "records": []', "}" }, real_dir .. "/snippet-policy.json")
vim.uv.fs_symlink(real_dir .. "/snippet-policy.json", cfg .. "/snippet-policy.json")
local path = cfg .. "/snippet-policy.json"
local got = P.read(path)
H.eq("a symlinked file reads", got.status, "ok")
local text = P.encode({ records = { P.validate({ collection = "c", state = "off" }) } })
H.ok("writes", P.write_text(path, text))
H.ok("the symlink is still a symlink", vim.uv.fs_lstat(path).type == "link")
H.eq("the target changed", read(real_dir .. "/snippet-policy.json"), text)
H.eq("no temporary file is left", #vim.fn.glob(real_dir .. "/*.tmp", false, true), 0)

vim.fn.writefile({ "{ broken" }, real_dir .. "/snippet-policy.json")
local damaged = P.read(path)
H.eq("a damaged file applies the last good copy", { damaged.status, #damaged.applied, damaged.applied[1].collection },
  { "damaged", 1, "c" })
H.eq("a damaged file is not moved", read(real_dir .. "/snippet-policy.json"), "{ broken\n")
os.remove(real_dir .. "/snippet-policy.json")
H.eq("a dangling symlink is unreadable, last good applied", { P.read(path).status, #P.read(path).applied }, { "unreadable", 1 })
H.eq("an absent file", P.read(T.tmp .. "/nowhere/snippet-policy.json").status, "absent")
H.eq("no file at all", P.read(false).status, "disabled")
vim.fn.mkdir(T.tmp .. "/ro", "p")
vim.uv.fs_chmod(T.tmp .. "/ro", 365) -- 0555
local ok, why = P.writable(T.tmp .. "/ro/snippet-policy.json")
H.ok("a read-only directory is not writable", not ok and why:find("read%-only"), why)
vim.uv.fs_chmod(T.tmp .. "/ro", 493)
H.done()
