-- Spike S4 (design §6.1, §7.2, §8.4, §22): what lazy.nvim and vim.pack
-- expose to snipdex's plugin-manager port: directories, install state,
-- names derived from URLs, the loading stack during config, and the User
-- events a reload pass listens to. Local fixture plugins only; nothing is
-- fetched.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local fx = T.fixtures

local lazypath
for _, app in ipairs({ "nvim", "noethervim" }) do
  local p = vim.fn.expand("~/.local/share/" .. app .. "/lazy/lazy.nvim")
  if vim.uv.fs_stat(p) then lazypath = p break end
end
H.skip_unless(lazypath, "lazy.nvim not installed")
vim.opt.rtp:prepend(lazypath)

local seen_loading
_G.SNIPDEX_S4_CONFIG = function()
  local loading = require("lazy.core.loader").loading
  local top = loading and loading[#loading]
  seen_loading = type(top) == "table" and top.name or top -- the plugin object, not its name
end

require("lazy").setup({
  { dir = fx .. "/fx-vscode", name = "fx-vscode" },
  -- A URL-style spec pointing at a local dir, to see the name lazy derives.
  { url = "https://github.com/example/luasnip-latex-snippets.nvim", dir = fx .. "/fx-runtime",
    config = function() _G.SNIPDEX_S4_CONFIG() end, lazy = true },
}, {
  root = T.tmp .. "/lazy", lockfile = T.tmp .. "/lazy-lock.json",
  install = { missing = false }, checker = { enabled = false }, change_detection = { enabled = false },
  readme = { enabled = false }, performance = { reset_packpath = false, rtp = { reset = false } },
})

local plugins = require("lazy.core.config").plugins
H.ok("a dir spec is listed by its name", plugins["fx-vscode"] ~= nil)
local p = plugins["fx-vscode"]
H.ok("plugin.dir is the directory", p and vim.fs.normalize(p.dir) == vim.fs.normalize(fx .. "/fx-vscode"), p and p.dir)
H.note("fx-vscode: _.installed = %s, dev = %s", tostring(p and p._ and p._.installed), tostring(p and p.dev))
H.ok("a URL spec is named by the URL's last part", plugins["luasnip-latex-snippets.nvim"] ~= nil,
  vim.inspect(vim.tbl_keys(plugins)))
H.ok("lazy's root option is readable", type(require("lazy.core.config").options.root) == "string")

require("lazy").load({ plugins = { "luasnip-latex-snippets.nvim" } })
H.ok("loader.loading's top is the plugin being configured", seen_loading == "luasnip-latex-snippets.nvim",
  tostring(seen_loading))

-- The User events a reload pass listens to (§8.4).
local manage = table.concat(vim.fn.readfile(lazypath .. "/lua/lazy/manage/init.lua"), "\n")
-- install, update, clean and restore are modes whose event is built as
-- "Lazy" .. Mode (manage/init.lua:22); sync fires LazySync explicitly (:214).
for _, ev in ipairs({ "install", "update", "clean", "restore" }) do
  H.ok("lazy has the `" .. ev .. "` mode", manage:find('mode = "' .. ev .. '"', 1, true) ~= nil)
end
H.ok("lazy builds User events as Lazy<Mode>", manage:find('("Lazy" .. mode:sub(1, 1):upper() .. mode:sub(2))', 1, true) ~= nil)
H.ok("lazy fires User LazySync explicitly", manage:find('pattern = "LazySync"', 1, true) ~= nil)

-- vim.pack (Neovim 0.12+): names come from the source too.
if vim.pack and vim.pack.add then
  local repo = T.tmp .. "/repo/fx-pack.nvim"
  vim.fn.mkdir(repo, "p")
  vim.fn.system({ "cp", "-R", fx .. "/fx-lua/.", repo })
  vim.fn.system({ "git", "-C", repo, "init", "-q" })
  vim.fn.system({ "git", "-C", repo, "add", "-A" })
  vim.fn.system({ "git", "-C", repo, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "x" })
  local ok, err = pcall(vim.pack.add, { { src = "file://" .. repo } }, { confirm = false })
  H.ok("vim.pack.add from a local repo", ok, err)
  local got = ok and vim.pack.get() or {}
  local entry = got[1]
  H.ok("vim.pack.get() lists it", entry ~= nil)
  if entry then
    H.ok("vim.pack names it by the source's last part", entry.spec and entry.spec.name == "fx-pack.nvim",
      vim.inspect(entry.spec))
    H.ok("vim.pack gives its path", type(entry.path) == "string" and vim.uv.fs_stat(entry.path) ~= nil)
    H.note("vim.pack.get() entry fields: %s", table.concat(vim.tbl_keys(entry), ", "))
  end
else
  H.note("vim.pack not available in this Neovim")
end

H.done()
