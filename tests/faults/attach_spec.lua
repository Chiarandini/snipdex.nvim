-- Fault injection (design §21.6): every attach check failing makes
-- snipdex stand down and say so, never raise; collections still load. A
-- miss in originals at run time stands it down too.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local function run(fault)
  local env = vim.fn.environ()
  env.SNIPDEX_FAULT = fault
  local r = vim.system({ "nvim", "--headless", "--clean", "-u", T.root .. "/tests/minimal_init.lua", "-l",
    T.root .. "/tests/faults/attach_child.lua" }, { env = env, text = true }):wait()
  return r.stdout ~= "" and r.stdout or r.stderr
end
local nil_dup = run("duplicate_nil")
H.ok("attach check 'duplicate_nil' failing: no raise, stands down (LuaSnip's own loaders then break)",
  nil_dup:find("^no raise | stood down: ") ~= nil, nil_dup)
for _, f in ipairs({ "params", "upvalues", "duplicate_shape", "invalidate" }) do
  local out = run(f)
  H.ok("attach check '" .. f .. "' failing: no raise, stands down, collections load",
    out:find("^no raise | stood down: ") ~= nil and out:find("snippets load", 1, true) ~= nil, out)
end
local miss = run("originals_miss")
H.ok("a miss in originals at run time stands snipdex down without raising",
  miss:find("add did not raise; a miss in originals", 1, true) ~= nil or miss:find("add did not raise;.*miss in originals") ~= nil, miss)
H.eq("no fault: attaches", run("none"), "no raise | attached | snippets load")
H.done()
