-- The policy file in the wild (design §9.3, §21.5a F-COMPAT): a newer
-- format, damage and its repair, a read-only directory, a symlink, no file
-- at all, and a record waiting for a plugin (S18, S22, S44, S52).
local H = require("helpers")
local T = _G.SNIPDEX_TEST
H.skip_unless(T.blink, "blink.cmp not installed")
local L = require("l2")

local notices = {}
vim.api.nvim_create_autocmd("User", { pattern = "SnipdexNotice", callback = function(ev)
  notices[#notices + 1] = ev.data
end })
local function count_notices(kind)
  return #vim.tbl_filter(function(n) return n.kind == kind end, notices)
end
local function write(text)
  local fd = assert(io.open(vim.uv.fs_realpath(L.policy_path) or L.policy_path, "wb"))
  fd:write(text)
  fd:close()
end

local GOOD = table.concat({
  "{",
  '  "version": 1,',
  '  "migrated": [],',
  '  "records": [',
  '{"collection":"fx-vscode","file":"snippets/markdown.json","name":"Heading","state":"off","_note":"mine"},',
  '{"collection":"not-installed","file":"x.json","name":"y","state":"off"}',
  "  ],",
  '  "zeta": {"keep":[1,2.5,true,null]}',
  "}",
  "",
}, "\n")
-- S44: the file is a symlink into a dotfiles repo.
local dot = T.tmp .. "/dotfiles"
vim.fn.mkdir(dot, "p")
vim.fn.mkdir(L.config, "p")
local fd = assert(io.open(dot .. "/snippet-policy.json", "wb"))
fd:write(GOOD)
fd:close()
vim.uv.fs_symlink(dot .. "/snippet-policy.json", L.policy_path)
local snipdex = L.start()
L.buf("markdown")
H.eq("a good file applies", L.tab("fxh"), "fxh")
H.eq("S18: a record naming a plugin not installed is pending",
  require("snipdex.identity").resolve({ collection = "not-installed", file = "x.json", name = "y" }),
  { status = "pending", why = "not installed" })

-- F-COMPAT: _ fields and unknown top-level members survive a write; S44.
L.set({ collection = "fx-vscode", file = "snippets/markdown.json", name = "Bold text" }, "off")
local text = L.policy()
H.ok("F-COMPAT: a _ field survives a write", text:find('"state":"off","_note":"mine"}', 1, true) ~= nil, text)
H.ok("F-COMPAT: an unknown top-level member survives, as written", text:find('"zeta": {"keep":[1,2.5,true,null]}', 1, true) ~= nil)
H.ok("S44: still a symlink", vim.uv.fs_lstat(L.policy_path).type == "link")
H.ok("S44: the target changed", io.open(dot .. "/snippet-policy.json"):read("*a"):find("Bold text", 1, true) ~= nil)
H.eq("S18: the pending record is kept", select(2, text:gsub("not%-installed", "")), 1)

-- F-COMPAT: a file of a later version.
local NEWER = '{\n  "version": 2,\n  "records": [{"collection":"x","state":"off","except":"tex"}]\n}\n'
write(NEWER)
snipdex.reread()
H.eq("F-COMPAT: the last good copy applies", L.tab("fxh"), "fxh")
local r = L.set({ collection = "fx-vscode", file = "snippets/markdown.json", name = "Heading" }, "on")
H.eq("F-COMPAT: actions are refused, naming the newer version", { r.saved, r.refused }, { false, "newer" })
H.eq("F-COMPAT: the file is left byte-identical", L.policy(), NEWER)

-- S52: damaged (merge conflict), then fixed.
local DAMAGED = '{\n  "version": 1,\n<<<<<<< HEAD\n  "records": []\n=======\n  "records": []\n>>>>>>> theirs\n}\n'
write(DAMAGED)
snipdex.reread()
H.eq("S52: the last good copy applies meanwhile", L.tab("fxh"), "fxh")
r = L.set({ collection = "fx-vscode", file = "snippets/markdown.json", name = "Heading" }, "on")
H.eq("S52: actions refused, naming the line", { r.refused, r.detail.line }, { "damaged", 3 })
snipdex.reread()
H.eq("S21: one damage notice, conflict named", { count_notices("damaged") >= 1, notices[#notices].conflict }, { true, true })
local before = count_notices("damaged")
snipdex.reread()
H.eq("the notice is not repeated", count_notices("damaged"), before)
write(GOOD)
snipdex.reread()
r = L.set({ collection = "fx-vscode", file = "snippets/markdown.json", name = "Heading" }, "on")
H.ok("S52: after the fix, actions persist", r.saved and L.tab("fxh") == "# ", vim.inspect(r))

-- S22: the config directory read-only (the symlink's target directory).
vim.uv.fs_chmod(dot, 365) -- 0555
r = L.set({ collection = "fx-vscode", file = "snippets/markdown.json", name = "Heading" }, "off")
local r2 = L.set({ collection = "fx-vscode", file = "snippets/markdown.json", name = "Heading" }, "off")
vim.uv.fs_chmod(dot, 493)
H.eq("S22: every action refused with its reason", { r.refused, r2.refused, r.detail.msg },
  { "not_writable", "not_writable", "the config directory is read-only" })
H.eq("S22: the unprompted notice once", count_notices("not_writable"), 1)

-- S18: after installing the plugin and restarting, the record applies.
local inst = T.tmp .. "/plugins/not-installed"
vim.fn.mkdir(inst, "p")
vim.fn.writefile({ '{ "contributes": { "snippets": [ { "language": "markdown", "path": "./x.json" } ] } }' },
  inst .. "/package.json")
vim.fn.writefile({ '{ "y": { "prefix": "fxy", "body": "why" } }' }, inst .. "/x.json")
local out = L.child([[local L = ... L.buf("markdown") return L.tab("fxy") .. "|" ..
  require("snipdex.identity").resolve({ collection = "not-installed", file = "x.json", name = "y" }).status]],
  { { name = "not-installed", dir = inst } })
H.eq("S18: applied after install and a restart; the record resolves", out, "fxy|resolved")
H.done()
