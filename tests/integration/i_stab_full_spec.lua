-- I-STAB over the large corpus (design §7.7): the fixtures plus
-- friendly-snippets and NoetherVim-tex, identical in 20 fresh processes,
-- with nothing credited outside its collection.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
H.skip_unless(vim.uv.fs_stat(T.friendly .. "/package.json"), "friendly-snippets missing: bash tests/deps.sh")
H.skip_unless(vim.uv.fs_stat(T.noethervim_tex .. "/LuaSnip"), "NoetherVim-tex missing")

local function child()
  local env = vim.fn.environ()
  env.SNIPDEX_FULL = "1"
  local r = vim.system({ "nvim", "--headless", "--clean", "-u", T.root .. "/tests/minimal_init.lua", "-l",
    T.root .. "/tests/integration/corpus_dump.lua" }, { env = env, text = true }):wait()
  return r.code == 0 and vim.split(r.stdout, "\n", { trimempty = true }) or nil, r.stderr
end

local first, err = child()
H.ok("the large corpus loads", first ~= nil, err)
first = first or {}
local by_collection, unnamed = {}, {}
for _, line in ipairs(first) do
  local id = vim.json.decode(vim.split(line, "\t")[3])
  by_collection[id.collection] = (by_collection[id.collection] or 0) + 1
  if id.unnamed then unnamed[id.collection .. ": " .. id.unnamed] = (unnamed[id.collection .. ": " .. id.unnamed] or 0) + 1 end
end
H.note("%d entries: %s", #first, vim.inspect(by_collection, { newline = " ", indent = "" }))
H.eq("unnamed are only the fixtures' deliberate cases", unnamed, {
  ["fx-lua: a trigger that repeats with no usable lines"] = 2,
  ["fx-runtime: a name repeated within a runtime collection"] = 2,
})
H.ok("NoetherVim-tex's snippets are its own",
  (by_collection["NoetherVim-tex"] or 0) > 50 and (by_collection["NoetherVim-tex/acronyms"] or 0) > 0
  and (by_collection["NoetherVim-tex/conventions"] or 0) > 0)
H.ok("friendly-snippets is there", (by_collection["friendly-snippets"] or 0) > 5000)

local same = 1
for _ = 2, 20 do
  if vim.deep_equal(child(), first) then same = same + 1 end
end
H.eq("I-STAB: identical in 20 fresh processes", same, 20)
H.done()
