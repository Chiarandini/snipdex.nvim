-- Spike S1 (design §8.2, §10.1, §11.1, §22): a prototype of the intake hook
-- on LuaSnip's internal snippet_collection.add_snippets, with the
-- `originals` table, tier offsets, the dead-or-alive rule and the two
-- wrappers, checked against blink.cmp's own LuaSnip source.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local fx = T.fixtures
H.skip_unless(T.blink, "blink.cmp not installed")
local ls = require("luasnip")
ls.setup({ loaders_store_source = true, enable_autosnippets = true })

-- Attach checks (§8.2).
local probe = ls.snippet("fxprobe", { ls.text_node("x") })
local dupmod = require("luasnip.nodes.duplicate")
local DUP_MATCHES = dupmod.duplicate_expandable(probe).matches
local dead_probe = ls.snippet("fxdead", { ls.text_node("x") })
dead_probe:invalidate()
local NO_MATCH = rawget(dead_probe, "matches")
local sc = require("luasnip.session.snippet_collection")
H.eq("add_snippets takes two parameters", debug.getinfo(sc.add_snippets, "u").nparams, 2)

-- The prototype hook.
local user_root = vim.uv.fs_realpath(fx .. "/user/LuaSnip")
local originals = setmetatable({}, { __mode = "k" })
local off = setmetatable({}, { __mode = "k" }) -- state, keyed by instance object
local order = {}
local function is_dup(i) return rawget(i, "_expandable") ~= nil end
local function base_of(i) return is_dup(i) and rawget(i, "_expandable") or i end
local function originals_of(i)
  local b = base_of(i)
  if not originals[b] then
    originals[b] = { show = b.show_condition, matches = b.matches, prio = rawget(b, "priority"), hidden = rawget(b, "hidden") }
  end
  return originals[b]
end
local function offset(file)
  if type(file) ~= "string" or not user_root then return 0 end
  local real = vim.uv.fs_realpath(vim.fs.dirname(file))
  return real and vim.startswith(real, user_root) and 20000 or 0
end
local orig_add = sc.add_snippets
sc.add_snippets = function(snippets, opts)
  order[#order + 1] = "hook"
  opts = opts or {}
  local pass = vim.tbl_extend("force", {}, opts)
  pass.override_priority, pass.default_priority = nil, nil
  for _, list in pairs(snippets) do
    for _, addable in ipairs(list) do
      local csrc = rawget(addable, "_source")
      for _, inst in ipairs(addable:retrieve_all()) do
        local o = originals_of(inst)
        if csrc and rawget(inst, "_source") == nil and not is_dup(inst) then rawset(inst, "_source", csrc) end
        local src = rawget(inst, "_source") or (is_dup(inst) and rawget(base_of(inst), "_source"))
        local p = opts.override_priority or o.prio or opts.default_priority or 1000
        rawset(inst, "priority", offset(src and src.file) + math.min(math.max(p, 1), 9999))
      end
    end
  end
  local r = orig_add(snippets, pass)
  for _, list in pairs(snippets) do
    for _, addable in ipairs(list) do
      for _, inst in ipairs(addable:retrieve_all()) do
        if rawget(inst, "matches") ~= NO_MATCH then -- alive
          local o = originals_of(inst)
          if is_dup(inst) and rawget(inst, "invalidated") then
            rawset(inst, "invalidated", false)
            rawset(inst, "hidden", o.hidden)
          end
          local m = is_dup(inst) and DUP_MATCHES or o.matches
          rawset(inst, "show_condition", function(ltc) if off[inst] then return false end return o.show(ltc) end)
          rawset(inst, "matches", function(self, ...) if off[inst] then return nil end return m(self, ...) end)
        end
      end
    end
  end
  return r
end
vim.api.nvim_create_autocmd("User", { pattern = "LuasnipSnippetsAdded", callback = function() order[#order + 1] = "event" end })

local function live(ft, trig, pred)
  for _, s in ipairs(ls.get_snippets(ft) or {}) do
    if s.trigger == trig and rawget(s, "matches") ~= NO_MATCH then
      local src = ls.snippet_source.get(s)
      if not pred or pred(src and src.file or "", s) then return s end
    end
  end
end
local function parsed_proxies(ft)
  local n = 0
  for _, s in ipairs(ls.get_snippets(ft) or {}) do
    local b = base_of(s)
    if rawget(b, "_snippet_string") ~= nil and rawget(b, "_snippet") ~= nil then n = n + 1 end
  end
  return n
end

-- Load: `all` first, so global.json's markdown and tex instances are duplicates.
require("luasnip.loaders.from_vscode").lazy_load({ paths = { fx .. "/fx-vscode" } })
require("luasnip.loaders.from_lua").lazy_load({ paths = { fx .. "/user/LuaSnip" } })
for _, ft in ipairs({ "all", "markdown" }) do
  for _, l in ipairs({ "from_vscode", "from_lua" }) do require("luasnip.loaders." .. l)._load_lazy_loaded_ft(ft) end
end
H.ok("the hook runs before the load event", order[1] == "hook" and not vim.tbl_contains(order, "event"))
vim.wait(50)
H.ok("the event arrives a tick later", vim.tbl_contains(order, "event"))
H.eq("no proxy parsed by loading and the hook", parsed_proxies("markdown"), 0)

local fxb = live("markdown", "fxb")
H.ok("a multi-prefix alias has its file (G2 fixed)", fxb and ls.snippet_source.get(fxb) ~= nil)
local mdate = live("markdown", "fxdate")
H.ok("global.json's markdown instance is a LuaSnip duplicate", mdate and is_dup(mdate))

-- blink.cmp's own LuaSnip source.
vim.cmd("enew")
vim.bo.filetype = "markdown"
local src = require("blink.cmp.sources.snippets.luasnip").new({})
local function menu(line)
  local got
  src:get_completions({ line = line, cursor = { 1, #line + 1 } }, function(r) got = r end)
  return vim.tbl_map(function(it) return it.label end, got.items)
end
H.ok("fxh is offered", vim.tbl_contains(menu("fx"), "fxh"))
H.eq("no proxy parsed by blink building its cache", parsed_proxies("markdown"), 0)

vim.keymap.set("i", "<C-k>", function() ls.expand() end)
local function tab(text)
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "" })
  H.feed("i" .. text .. "<C-k><Esc>")
  if ls.session.current_nodes[vim.api.nvim_get_current_buf()] then pcall(ls.unlink_current) end
  return vim.api.nvim_buf_get_lines(0, 0, 1, false)[1]
end

-- Tier offsets: your `b` beats a plugin `b` with priority 5000.
H.eq("your b wins Tab over a priority-5000 plugin b", tab("x b"), "x ****")

-- State through the wrappers, no refresh.
local fxh = live("markdown", "fxh")
off[fxh] = true
H.ok("off: gone from the next menu, no refresh", not vim.tbl_contains(menu("fx"), "fxh"))
H.eq("off: Tab does not expand", tab("fxh"), "fxh")
H.eq("a state pass parses no proxy", parsed_proxies("markdown"), 0)
off[fxh] = nil
H.ok("on: back in the menu", vim.tbl_contains(menu("fx"), "fxh"))
H.eq("on: Tab expands", tab("fxh"), "# ")

-- Duplicates read the original's unwrapped values: switching the `all`
-- instance off leaves the markdown duplicate offered.
local adate = live("all", "fxdate")
off[adate] = true
H.ok("the markdown duplicate stays offered when the `all` original is off",
  vim.tbl_contains(menu("fx"), "fxdate"))
off[adate] = nil

-- Dead or alive: a leftover second registration invalidates the first one's
-- cached originals; after ls.cleanup() the cache hands out duplicates born
-- invalidated, which still expand on Tab. The rule wraps them anyway.
require("luasnip.loaders.from_vscode").load({ paths = { fx .. "/fx-vscode" }, include = { "markdown" } })
ls.cleanup()
require("luasnip.loaders.from_vscode").load({ paths = { fx .. "/fx-vscode" }, include = { "markdown" } })
local reborn = live("markdown", "fxh")
H.ok("after cleanup the markdown fxh is a duplicate", reborn and is_dup(reborn))
H.ok("its inherited invalidated flag was reset", reborn and rawget(reborn, "invalidated") == false)
off[reborn] = true
H.eq("switching it off reaches Tab", tab("fxh"), "fxh")
off[reborn] = nil
H.eq("and on again", tab("fxh"), "# ")

H.done()
