-- Phase 2's performance budgets (design §21.7): resolving state under 5 ms
-- per 1,000 instances with no proxy parsed, and blink's menu request no
-- more than 1 ms slower with the wrappers. Over the large corpus.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
H.skip_unless(T.blink and vim.uv.fs_stat(T.friendly .. "/package.json"), "blink.cmp or friendly-snippets missing")
local C = require("corpus")
assert(C.load_full())
local intake, state = require("snipdex.intake"), require("snipdex.state")
vim.cmd("enew")
vim.bo.filetype = "markdown"

local function parsed()
  local n = 0
  intake.each(function(inst)
    local b = intake.base_of(inst)
    if rawget(b, "_snippet_string") ~= nil and rawget(b, "_snippet") ~= nil then n = n + 1 end
  end)
  return n
end
local before = parsed()
-- A state pass over every instance applying in markdown, cold (a new
-- generation) and repeated.
local ctx = state.context({ win = 0 })
local applying = 0
intake.each(function(inst, info)
  for _, ft in ipairs(info.ftlist) do
    if ctx.Eorder[ft] then applying = applying + 1 break end
  end
end)
-- What blink and Tab ask: every instance applying in a context, right
-- after a generation change (nothing cached). The context's filetypes are
-- chosen so that about 1,000 instances apply, which is what the budget is
-- stated for.
local fts, n_apply = {}, 0
local per_ft = {}
intake.each(function(_, info)
  for _, ft in ipairs(info.ftlist) do per_ft[ft] = (per_ft[ft] or 0) + 1 end
end)
local ordered = vim.tbl_keys(per_ft)
table.sort(ordered)
for _, ft in ipairs(ordered) do
  if n_apply >= 1000 then break end
  if ft ~= "all" then
    fts[#fts + 1] = ft
    n_apply = n_apply + per_ft[ft]
  end
end
local E = vim.list_extend(vim.deepcopy(fts), { "all" })
ctx = state.context({ F = fts, E = E })
applying = 0
local apply_list = {}
intake.each(function(inst, info)
  for _, ft in ipairs(info.ftlist) do
    if ctx.Eorder[ft] then apply_list[#apply_list + 1] = inst; applying = applying + 1 break end
  end
end)
local runs = {}
for i = 1, 15 do
  require("snipdex.store")._reset() -- a new generation: everything recomputed
  ctx = state.context({ F = fts, E = E })
  local t0 = vim.uv.hrtime()
  for _, inst in ipairs(apply_list) do state.visible(inst, ctx) end
  runs[i] = (vim.uv.hrtime() - t0) / 1e6
end
table.sort(runs)
local per1000 = runs[8] / applying * 1000
local loaded = 0
intake.each(function() loaded = loaded + 1 end)
H.note("state pass, cold: %d of %d loaded instances apply (%d filetypes); median %.2f ms, %.2f ms per 1,000",
  applying, loaded, #fts, runs[8], per1000)
H.ok("resolving state: under 5 ms per 1,000 instances", per1000 < 5)
H.eq("a state pass parses no proxy", parsed(), before)

local function child(mode)
  local env = vim.fn.environ()
  env.SNIPDEX_PERF = mode
  local r = vim.system({ "nvim", "--headless", "--clean", "-u", T.root .. "/tests/minimal_init.lua", "-l",
    T.root .. "/tests/perf/blink_request.lua" }, { env = env, text = true }):wait()
  local ms, n = r.stdout:match("([%d.]+) (%d+)")
  return tonumber(ms), tonumber(n), r.stderr
end
local base, bn, berr = child("off")
local with, wn, werr = child("on")
H.ok("both runs measured", base and with, (berr or "") .. (werr or ""))
H.note("blink request in markdown: %.3f ms without snipdex (%d items), %.3f ms with (%d items)", base or -1, bn or 0,
  with or -1, wn or 0)
H.ok("blink's menu request: no more than 1 ms slower", with and base and with - base <= 1)
H.done()
