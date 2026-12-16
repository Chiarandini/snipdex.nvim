--- The L2 harness for policy and state (design §21.1): the fixture corpus
--- through snipdex with a policy file in a throwaway config directory,
--- blink.cmp's own LuaSnip source for menus, real keys for Tab.
local T = _G.SNIPDEX_TEST
local fx = T.fixtures
local C = require("corpus")
local L = {}

L.config = T.tmp .. "/config"
L.policy_path = L.config .. "/snippet-policy.json"

--- NoetherVim's layer-2 defaults (§15.3), with fx-manifest as the curated
--- collection standing in for NoetherVim-tex (it serves markdown).
function L.noethervim_defaults(curated_ids)
  return function(collections, host)
    local third = (host or {}).third_party or {}
    local out = {}
    if not third.autosnippets then out[#out + 1] = { tier = "plugin", kind = "auto", state = "off" } end
    if not third.on_curated_filetypes then
      local fts = {}
      for _, c in ipairs(collections) do
        if vim.tbl_contains(curated_ids, c.id) then
          for _, f in pairs(c.files) do
            for _, ft in ipairs(f.fts) do fts[ft] = true end
          end
        end
      end
      for ft in pairs(fts) do
        if ft ~= "all" then out[#out + 1] = { tier = "plugin", ft = ft, state = "off" } end
      end
    end
    return out
  end
end

---@param opts? { policy: string?, host_defaults: function?, host_config: table?, curated: string[]?, no_runtime: boolean?, plugins: table[]?, user_root: string? }
function L.start(opts)
  opts = opts or {}
  vim.fn.mkdir(L.config, "p")
  if opts.policy then
    local fd = assert(io.open(L.policy_path, "wb"))
    fd:write(opts.policy)
    fd:close()
  end
  local ls = require("luasnip")
  ls.setup({ loaders_store_source = true, enable_autosnippets = true, update_events = "TextChanged,TextChangedI" })
  local list = C.plugins()
  for _, p in ipairs(opts.plugins or {}) do list[#list + 1] = p end
  C.stub_port(list)
  local snipdex = require("snipdex")
  snipdex.setup({
    user_root = opts.user_root or (fx .. "/user/LuaSnip"),
    policy_file = L.policy_path,
    curated = opts.curated or { "fx-manifest", "fx-manifest/*" },
    host_config = function() return opts.host_config or {} end,
    host_defaults = opts.host_defaults,
  })
  local ok, why = snipdex.attach()
  assert(ok, why)
  if not opts.no_runtime then
    package.path = fx .. "/fx-runtime/lua/?.lua;" .. fx .. "/fx-runtime/lua/?/init.lua;" .. package.path
    require("fx_runtime").setup()
  end
  vim.keymap.set({ "i", "s" }, "<C-k>", function() ls.expand() end)
  return snipdex
end

--- A fresh buffer of a filetype (LuaSnip loads it on FileType).
function L.buf(ft)
  vim.cmd("enew!")
  vim.bo.filetype = ft
  return vim.api.nvim_get_current_buf()
end

local src
--- Labels blink's LuaSnip source offers for `line` in the current buffer.
function L.menu(line, source_opts)
  local s_ = source_opts and require("blink.cmp.sources.snippets.luasnip").new(source_opts) or nil
  src = src or require("blink.cmp.sources.snippets.luasnip").new({})
  local use = s_ or src
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { line })
  vim.api.nvim_win_set_cursor(0, { 1, #line })
  local got
  use:get_completions({ line = line, cursor = { 1, #line }, bufnr = vim.api.nvim_get_current_buf() },
    function(r) got = r end)
  local out = {}
  for _, it in ipairs(got and got.items or {}) do out[#out + 1] = it.label end
  L.last_items = got and got.items or {}
  -- blink's sources share one augroup for their cache resets, cleared by
  -- each new source: after a special one, the default is rebuilt.
  if s_ then src = nil end
  return out
end
function L.offered(line, label) return vim.tbl_contains(L.menu(line), label) end

--- Type `text` then Tab (mapped to ls.expand); the resulting line.
function L.tab(text)
  local ls = require("luasnip")
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "" })
  vim.api.nvim_feedkeys(vim.keycode("i" .. text .. "<C-k><Esc>"), "tx", false)
  if ls.session.current_nodes[vim.api.nvim_get_current_buf()] then pcall(ls.unlink_current) end
  return vim.api.nvim_buf_get_lines(0, 0, 1, false)[1]
end

--- Type `text` as keys (autosnippets fire as you type); the resulting line.
function L.type(text)
  local ls = require("luasnip")
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "" })
  vim.api.nvim_feedkeys(vim.keycode("i" .. text .. "<Esc>"), "tx", false)
  if ls.session.current_nodes[vim.api.nvim_get_current_buf()] then pcall(ls.unlink_current) end
  return vim.api.nvim_buf_get_lines(0, 0, 1, false)[1]
end

--- The policy file's text, or nil.
function L.policy()
  local fd = io.open(L.policy_path, "rb")
  if not fd then return nil end
  local t = fd:read("*a")
  fd:close()
  return t
end

--- One selector, in the current window unless a context is given.
function L.set(sel, want, ctx)
  return require("snipdex").set({ { selector = sel, ctx = ctx or { win = vim.api.nvim_get_current_win() } } }, want)
end

--- A row of `snippets()` in the current window by trigger (and name).
function L.row(trig, name, ctx)
  for _, r in ipairs(require("snipdex").snippets(ctx or { win = vim.api.nvim_get_current_win() })) do
    if vim.tbl_contains(r.triggers, trig) and (not name or r.id.name == name) then return r end
  end
end

--- Run `code` in a fresh process started on the same config and policy
--- file (a restart, or a second instance); returns what it prints.
function L.child(code, plugins, root)
  local env = vim.fn.environ()
  env.SNIPDEX_L2_CODE = code
  env.SNIPDEX_L2_PLUGINS = plugins and vim.json.encode(plugins) or nil
  env.SNIPDEX_L2_ROOT = root
  env.SNIPDEX_TMP = T.tmp
  local r = vim.system({ "nvim", "--headless", "--clean", "-u", T.root .. "/tests/minimal_init.lua", "-l",
    T.root .. "/tests/integration/l2_child.lua" }, { env = env, text = true }):wait()
  return vim.trim(r.stdout or ""), r.stderr
end

return L
