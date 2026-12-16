-- One attach fault (§21.6), chosen by SNIPDEX_FAULT; prints the outcome.
local C = require("corpus")
local ls = require("luasnip")
ls.setup({ loaders_store_source = true })
local fault = vim.env.SNIPDEX_FAULT
local sc = require("luasnip.session.snippet_collection")
if fault == "params" then
  local orig = sc.add_snippets
  sc.add_snippets = function(a, b, _) return orig(a, b) end
elseif fault == "upvalues" then
  local orig = ls.snippet
  ls.snippet = function(...)
    local s = orig(...)
    rawset(s, "resolveExpandParams", function() return {} end)
    return s
  end
elseif fault == "duplicate_nil" then
  require("luasnip.nodes.duplicate").duplicate_expandable = nil
elseif fault == "duplicate_shape" then
  require("luasnip.nodes.duplicate").duplicate_expandable = function() return {} end
elseif fault == "invalidate" then
  require("luasnip.nodes.snippet").Snippet.invalidate = function(self) self.invalidated = true end
end
C.stub_port(C.plugins())
local snipdex = require("snipdex")
snipdex.setup({ user_root = _G.SNIPDEX_TEST.fixtures .. "/user/LuaSnip", policy_file = false })
local ok, a, why = pcall(snipdex.attach)
local out = { ok and "no raise" or ("raised: " .. tostring(a)) }
if ok then
  out[#out + 1] = a and "attached" or ("stood down: " .. tostring(why))
  -- Without duplicate_expandable LuaSnip's own loaders break; there is
  -- nothing for snipdex to keep loading.
  if fault == "duplicate_nil" then
    io.stdout:write(table.concat(out, " | "))
    os.exit(0)
  end
  snipdex.load(nil, "markdown")
  local n = 0
  for _, s in ipairs(ls.get_snippets("markdown") or {}) do if s.trigger == "fxh" then n = n + 1 end end
  out[#out + 1] = n > 0 and "snippets load" or "nothing loaded"
end
if fault == "originals_miss" and ok then
  -- A wrapped base re-added after its originals entry was lost.
  local intake = require("snipdex.intake")
  local inst
  for _, s in ipairs(ls.get_snippets("markdown") or {}) do
    if s.trigger == "fxprio" and intake.alive(s) then inst = s end
  end
  intake._state().originals[intake.base_of(inst)] = nil
  local rok = pcall(ls.add_snippets, "markdown", { inst })
  out[#out + 1] = (rok and "add did not raise" or "add raised") .. "; " .. tostring(intake.stood_down())
end
io.stdout:write(table.concat(out, " | "))
os.exit(0)
