-- Copies (design §12, §13), the matrix's copy rows: create, take effect on
-- save, the original replaced where the copy applies; expired, diff,
-- acknowledge; orphaned, unlink; identical, restore; file protection.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
H.skip_unless(T.blink, "blink.cmp not installed")
local fx = T.fixtures
local C = require("corpus")
local L = require("l2")
local ls = require("luasnip")

-- A writable root of yours, and fx-updatable installed under lazy's root.
local root = L.config .. "/LuaSnip"
vim.fn.mkdir(L.config, "p")
vim.system({ "cp", "-R", fx .. "/user/LuaSnip", root }):wait()
local lazy = T.tmp .. "/lazy"
local upd = lazy .. "/fx-updatable"
local function tree(v)
  vim.fn.delete(upd .. "/luasnippets", "rf")
  vim.fn.mkdir(upd, "p")
  vim.system({ "cp", "-R", fx .. "/fx-updatable/" .. v .. "/luasnippets", upd .. "/luasnippets" }):wait()
end
tree("v1")
C.installed_root = lazy
local notices = {}
vim.api.nvim_create_autocmd("User", { pattern = "SnipdexNotice", callback = function(ev) notices[#notices + 1] = ev.data end })
local function count(kind) return #vim.tbl_filter(function(n) return n.kind == kind end, notices) end
local snipdex = L.start({ user_root = root, plugins = { { name = "fx-updatable", dir = upd } } })

local function lines(buf) return vim.api.nvim_buf_get_lines(buf, 0, -1, false) end
local function save(buf)
  vim.api.nvim_buf_call(buf, function() vim.cmd("silent write") end)
  vim.wait(300, function() return false end)
end
local function row(ft, trig, collection)
  for _, r in ipairs(snipdex.snippets({ ft = ft })) do
    if vim.tbl_contains(r.triggers, trig) and (not collection or r.collection == collection) then return r end
  end
end

-- Refusals: yours, runtime.
L.buf("markdown")
H.eq("a snippet of yours is not copied: it opens", snipdex.copy(row("markdown", "fxprio").id, { ft = "markdown" }).refused, "yours")
H.eq("a runtime snippet cannot be copied", snipdex.copy({ collection = "fx-runtime", name = "runtime one" }, { ft = "tex" }).refused,
  "runtime")

-- JSON single-prefix: create, take effect on save, replaced only where it applies.
local heading = row("markdown", "fxh", "fx-vscode")
local r = snipdex.copy(heading.id, { ft = "markdown" })
H.eq("copied into <root>/<ft>/<plugin>.lua", r.path, vim.fs.normalize(root) .. "/markdown/fx-vscode.lua")
local text = table.concat(lines(r.buf), "\n")
H.ok("the buffer is unsaved", vim.bo[r.buf].modified)
H.ok("it has the pcall header", text:find('local ok_sd, sd = pcall(require, "snipdex")', 1, true) ~= nil, text)
H.ok("and binds parse", text:find('local parse = require("luasnip").parser.parse_snippet', 1, true) ~= nil)
H.ok("the link names the original with its hash",
  text:find('{ collection = "fx-vscode", file = "snippets/markdown.json", name = "Heading", hash = "snipdex1:sha256:', 1, true) ~= nil, text)
H.ok("the body is a parse() with the original's options",
  text:find('parse({ trig = "fxh", name = "Heading", dscr = "Heading" }, [[\n# ${0}]], { trim_empty = false, dedent = false })', 1, true) ~= nil, text)
H.eq("copying again finds the unsaved copy", snipdex.copy(heading.id, { ft = "markdown" }).pending, true)
-- Edit the copy so it is told apart, then save.
vim.api.nvim_buf_call(r.buf, function() vim.cmd([[silent %s/# \${0}/## ${0}/]]) end)
save(r.buf)
L.buf("markdown")
H.eq("after saving, Tab expands the copy", L.tab("fxh"), "## ")
H.eq("the original reads replaced", row("markdown", "fxh", "fx-vscode").state, "replaced")
H.eq("offered once", #vim.tbl_filter(function(l) return l == "fxh" end, L.menu("fx")), 1)
L.buf("rmd")
H.eq("in rmd, where the copy does not apply, the original expands", L.tab("fxh"), "# ")

-- JSON multi-prefix: an ms() copy; both aliases expand it.
L.buf("markdown")
local bold = row("markdown", "fxbold", "fx-vscode")
r = snipdex.copy(bold.id, { ft = "markdown" })
text = table.concat(lines(r.buf), "\n")
H.ok("a multi-prefix copy is an ms()", text:find('ms({ { trig = "fxbold" }, { trig = "fxb" }, common = { name = "Bold text", dscr = "multi-prefix entry" } }, parse(nil, [[\n**${1}**$0]], { trim_empty = false, dedent = false }))', 1, true) ~= nil, text)
H.ok("and binds ms", text:find('local ms = require("luasnip").multi_snippet', 1, true) ~= nil)
vim.api.nvim_buf_call(r.buf, function() vim.cmd([[silent %s/\*\*\${1}\*\*\$0/__${1}__$0/]]) end)
save(r.buf)
L.buf("markdown")
H.eq("both aliases expand the copy", { L.tab("fxbold"), L.tab("fxb") }, { "____", "____" })

-- Curated Lua: extraction with its helpers.
local main = row("markdown", "fxmain", "fx-manifest")
r = snipdex.copy(main.id, { ft = "markdown" })
text = table.concat(lines(r.buf), "\n")
H.eq("a Lua copy goes to its plugin's file", r.path, vim.fs.normalize(root) .. "/markdown/fx-manifest.lua")
H.ok("it carries the call and the local it uses", text:find('local ls = require("luasnip")', 1, true) ~= nil
  and text:find('ls.snippet({ trig = "fxmain" }, { ls.text_node("main") })', 1, true) ~= nil, text)
H.ok("and its link with a hint and hash", text:find('name = "fxmain", hint = { trigger = "fxmain", nth = 1 }, hash = "snipdex1:sha256:', 1, true) ~= nil, text)
save(r.buf)
L.buf("markdown")
H.eq("the Lua copy replaces its original", row("markdown", "fxmain", "fx-manifest").state, "replaced")
local copy_row = row("markdown", "fxmain", "@user")
H.eq("an unchanged copy reads identical", copy_row.copy.status, "identical")

-- Restore: the copy's block leaves the buffer; saving brings the original back.
local rr = snipdex.restore(copy_row.id)
H.ok("restore edits the buffer, unsaved", rr.buf and vim.bo[rr.buf].modified)
H.ok("the copy is gone from it", not table.concat(lines(rr.buf), "\n"):find("fxmain", 1, true))
save(rr.buf)
L.buf("markdown")
H.eq("after saving, the original is back", row("markdown", "fxmain", "fx-manifest").state, "on")

-- Expired: the plugin updates under the copy.
L.buf("markdown")
local up = row("markdown", "fxup", "fx-updatable")
r = snipdex.copy(up.id, { ft = "markdown" })
save(r.buf)
L.buf("markdown")
H.eq("the plugin's fxup is replaced", row("markdown", "fxup", "fx-updatable").state, "replaced")
tree("v2")
vim.api.nvim_exec_autocmds("User", { pattern = "LazyUpdate" })
vim.wait(500, function() return count("expired") > 0 end)
H.eq("v1 -> v2: one out-of-date notice", count("expired"), 1)
local mine = row("markdown", "fxup", "@user")
H.eq("the copy reads expired", mine.copy.status, "expired")
H.ok("the reason column says so", mine.reason:find("expired", 1, true) ~= nil, mine.reason)
local orig = snipdex.original(up.id)
H.ok("the diff side holds the new original", table.concat(orig.text, "\n"):find('"two"', 1, true) ~= nil)
vim.api.nvim_exec_autocmds("User", { pattern = "LazySync" })
vim.wait(100)
H.eq("the notice is not repeated", count("expired"), 1)
local ack = snipdex.acknowledge(mine.id)
H.ok("acknowledge rewrites the hash in the buffer, unsaved", ack.buf and vim.bo[ack.buf].modified)
save(ack.buf)
L.buf("markdown")
H.eq("acknowledged: no longer expired", row("markdown", "fxup", "@user").copy.status, "ok")

-- Orphaned: the key is renamed upstream.
tree("v3")
vim.api.nvim_exec_autocmds("User", { pattern = "LazyUpdate" })
vim.wait(500, function() return count("orphaned") > 0 end)
H.eq("v2 -> v3: one orphaned notice", count("orphaned"), 1)
L.buf("markdown")
H.eq("the copy reads orphaned", row("markdown", "fxup", "@user").copy.status, "orphaned")
H.eq("and still expands", L.tab("fxup"), "one")
H.eq("the renamed original is on, not rebound", row("markdown", "fxup2", "fx-updatable").state, "on")
local un = snipdex.acknowledge(row("markdown", "fxup", "@user").id)
H.ok("on an orphaned copy, acknowledge unlinks", un.unlinked and not table.concat(lines(un.buf), "\n"):find("fx-updatable", 1, true))

-- v4: the file is removed; its snippets go.
tree("v4")
vim.api.nvim_exec_autocmds("User", { pattern = "LazyUpdate" })
vim.wait(300)
L.buf("markdown")
H.eq("v3 -> v4: the removed file's snippets are gone", row("markdown", "fxup2", "fx-updatable"), nil)

-- File protection (§13).
vim.cmd("edit " .. upd .. "/luasnippets/tex.lua")
H.ok("an installed plugin's file opens readonly and nomodifiable", vim.bo.readonly and not vim.bo.modifiable)
vim.cmd("edit " .. fx .. "/fx-vscode/snippets/markdown.json")
H.ok("a checkout's file opens readonly, still modifiable", vim.bo.readonly and vim.bo.modifiable)
vim.cmd("edit " .. root .. "/markdown.lua")
H.ok("your file is editable", not vim.bo.readonly and vim.bo.modifiable)
H.eq("access()", { (snipdex.access(upd .. "/luasnippets/tex.lua")), (snipdex.access(root .. "/markdown.lua")) },
  { "installed", "yours" })
H.done()
