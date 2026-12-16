-- S28: markdown loaded before `all`, fxdate offered once. S65: a per-file
-- symlink inside your root. S73: a symlinked <ft>/ directory inside it.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
H.skip_unless(T.blink, "blink.cmp not installed")
local L = require("l2")

local env = vim.fn.environ()
local r = vim.system({ "nvim", "--headless", "--clean", "-u", T.root .. "/tests/minimal_init.lua", "-l",
  T.root .. "/tests/integration/s28_child.lua" }, { env = env, text = true }):wait()
H.eq("S28: markdown first, then all: offered once", r.stdout, "markdown holds the original|1")

local root = L.config .. "/LuaSnip"
local dot = T.tmp .. "/dotfiles"
vim.fn.mkdir(root, "p")
vim.fn.mkdir(dot .. "/texdir", "p")
local function write(path, body)
  vim.fn.writefile({ 'local ls = require("luasnip")',
    ('return { ls.snippet({ trig = "%s" }, { ls.text_node("%s") }) }'):format(body[1], body[2]) }, path)
end
write(dot .. "/markdown.lua", { "fxlinked", "v1" })
write(dot .. "/texdir/a.lua", { "fxtexdir", "t" })
vim.uv.fs_symlink(dot .. "/markdown.lua", root .. "/markdown.lua")
vim.uv.fs_symlink(dot .. "/texdir", root .. "/tex")
local snipdex = L.start({ user_root = root })
local function row(ft, trig)
  for _, rr in ipairs(snipdex.snippets({ ft = ft })) do
    if vim.tbl_contains(rr.triggers, trig) then return rr end
  end
end
H.eq("S65: a per-file symlink's snippets are yours, by their LuaSnip/ path",
  row("markdown", "fxlinked").id, { collection = "@user", file = "markdown.lua", name = "fxlinked",
    hint = { trigger = "fxlinked", nth = 1 } })
H.eq("S73: a symlinked <ft>/ directory's snippets are yours, by their LuaSnip/<ft>/ path",
  row("tex", "fxtexdir").id, { collection = "@user", file = "tex/a.lua", name = "fxtexdir",
    hint = { trigger = "fxtexdir", nth = 1 } })
-- Saving through the link reloads. LuaSnip's libuv watcher catches this
-- only sometimes, so snipdex notifies its watchers of the path inside the
-- root; the spy shows the bridge itself fired, whatever libuv does.
local fsw = require("luasnip.loaders.fs_watchers")
local notified = {}
local orig_notify = fsw.write_notify
fsw.write_notify = function(p) notified[#notified + 1] = p return orig_notify(p) end
vim.cmd("edit " .. root .. "/markdown.lua")
vim.cmd([[silent %s/v1/v2/]])
vim.cmd("silent write")
fsw.write_notify = orig_notify
H.eq("S65: the bridge notified the watcher of the path inside the root", notified,
  { vim.uv.fs_realpath(root) .. "/markdown.lua" })
L.buf("markdown")
local ok = vim.wait(6000, function() return L.tab("fxlinked") == "v2" end, 200)
H.ok("S65: saving through the link reloads it", ok, L.tab("fxlinked"))
H.done()
