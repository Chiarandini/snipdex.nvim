-- M-DIFF (design §17): on the fixture corpus, the set of snippets off
-- before equals the set off after the converter, minus exactly what its
-- report lists, plus the "newly reached" class (aliases today's system
-- could not name). The oracle is tests/characterisation/today_store.json,
-- recorded from today's NoetherVim in Phase 0; the scenarios are the same
-- old inputs.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local oracle = vim.json.decode(table.concat(vim.fn.readfile(T.root .. "/tests/characterisation/today_store.json"), "\n"))

-- The Phase 0 scenarios (today_store_spec.lua), with the oracle's line
-- for the old line-based record taken from the fixture.
local maths_line
for i, l in ipairs(vim.fn.readfile(T.fixtures .. "/fx-lua/luasnippets/markdown.lua")) do
  if l:find('name = "fxiff maths"', 1, true) then maths_line = i end
end
local L, V = "luasnippets/markdown.lua", "snippets/markdown.json"
local scenarios = {
  { "config: one trigger", { { ft = "markdown", owner = "fx-lua", file = L, trigger = "fxlow" } }, {} },
  { "config: nth picks the second fxiff", { { ft = "markdown", owner = "fx-lua", file = L, trigger = "fxiff", nth = 2 } }, {} },
  { "config: a trigger without nth means every match", { { ft = "markdown", owner = "fx-lua", file = L, trigger = "fxiff" } }, {} },
  { "config: an old line-based record", { { ft = "markdown", owner = "fx-lua", file = L, trigger = "fxiff", line = maths_line } }, {} },
  { "config: a whole file", { { ft = "markdown", owner = "fx-lua", file = "luasnippets/markdown/more.lua" } }, {} },
  { "config: no ft covers every filetype the file serves", { { owner = "fx-vscode", file = "snippets/global.json", trigger = "fxdate" } }, {} },
  { "config: a trigger now unnamed", { { ft = "markdown", owner = "fx-lua", file = "luasnippets/markdown/more.lua", trigger = "fxsame" } }, {}, false, "unnamed" },
  { "config: nth on a JSON file", { { ft = "markdown", owner = "fx-vscode", file = V, trigger = "fxdup", nth = 1 } }, {}, false, "unreliable" },
  { "toggle: off", {}, { { ft = "markdown", owner = "fx-vscode", file = V, trigger = "fxh", state = "off" } } },
  { "toggle: on beats config off", { { ft = "markdown", owner = "fx-lua", file = L, trigger = "fxlow" } },
    { { ft = "markdown", owner = "fx-lua", file = L, trigger = "fxlow", state = "on" } } },
  { "toggle: a whole file, one snippet back on", {}, {
    { ft = "markdown", owner = "fx-lua", file = "luasnippets/markdown/more.lua", state = "off" },
    { ft = "markdown", owner = "fx-vscode", file = V, state = "off" },
    { ft = "markdown", owner = "fx-vscode", file = V, trigger = "fxh", state = "on" } } },
  { "replaces: an old-shape copy", {}, {}, true },
}

local n = 0
local function child(sc)
  n = n + 1
  local env = vim.fn.environ()
  -- A fresh start: its own scratch, state and config directories.
  local dir = T.tmp .. "/run" .. n
  vim.fn.mkdir(dir, "p")
  env.SNIPDEX_TMP, env.XDG_STATE_HOME, env.XDG_CONFIG_HOME = dir, dir .. "/xstate", dir .. "/xconfig"
  env.SNIPDEX_SCENARIO = vim.json.encode({ disabled = sc[2], toggles = sc[3], copy = sc[4] or false })
  local r = vim.system({ "nvim", "--headless", "--clean", "-u", T.root .. "/tests/minimal_init.lua", "-l",
    T.root .. "/tests/converter/mdiff_child.lua" }, { env = env, text = true }):wait()
  local ok, out = pcall(vim.json.decode, r.stdout)
  return ok and out or nil, r.stderr
end

local function strip(s) return (s:gsub(" %a+ %(", " (")) end -- drop the oracle's source column
for _, sc in ipairs(scenarios) do
  local name = sc[1]
  local out, err = child(sc)
  if not out then
    H.ok(name .. ": the converter ran", false, err)
  else
    local before = vim.tbl_map(strip, oracle[name])
    table.sort(before)
    local newly = {}
    for _, l in ipairs(out.newly) do newly[l] = true end
    -- after, minus the newly reached class, equals before minus exactly the
    -- snippets the report's listed records name (by class).
    local after = vim.tbl_filter(function(l) return not newly[l] end, out.off)
    local named_by_listed = function(l)
      for _, x in ipairs(out.listed) do
        if l:find("^" .. vim.pesc(x.trigger or "") .. " ") and l:find("(" .. x.file .. ")", 1, true) then return true end
      end
    end
    local expected = vim.tbl_filter(function(l) return not named_by_listed(l) end, before)
    H.eq("M-DIFF " .. name, after, expected)
    local classes = vim.tbl_map(function(x) return x.class end, out.listed)
    H.eq("M-DIFF " .. name .. ": listed", classes, sc[5] and { sc[5] } or {})
    H.eq("M-DIFF " .. name .. ": not refused", out.report.refused, nil)
    if #out.newly > 0 then H.note("%s: newly reached %s", name, table.concat(out.newly, "; ")) end
  end
end
H.done()
