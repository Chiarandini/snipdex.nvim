-- F-IDS (design §21.5a, E64): a plugin adopting a manifest with an id-less
-- main entry, moving its root, or being forked under another install name
-- keeps every identity, so every record and link keeps matching.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local fx = T.fixtures

local function child(dir, name)
  local env = vim.fn.environ()
  env.SNIPDEX_LAYOUT_DIR, env.SNIPDEX_LAYOUT_NAME = dir, name
  local r = vim.system({ "nvim", "--headless", "--clean", "-u", T.root .. "/tests/minimal_init.lua", "-l",
    T.root .. "/tests/integration/layout_dump.lua" }, { env = env, text = true }):wait()
  if r.code ~= 0 then H.note("child failed: %s", r.stderr) end
  return vim.split(r.stdout or "", "\n", { trimempty = true })
end
local function layout(name, files)
  local dir = T.tmp .. "/" .. name
  for dest, src in pairs(files) do
    vim.fn.mkdir(vim.fs.dirname(dir .. "/" .. dest), "p")
    if type(src) == "table" then
      vim.fn.writefile(src, dir .. "/" .. dest)
    else
      vim.system({ "cp", "-R", src, dir .. "/" .. dest }):wait()
    end
  end
  return dir
end
local function manifest(entries, name)
  local m = { version = 1, name = name, collections = entries }
  return { vim.json.encode(m) }
end

-- Lua: conventions, then a manifest, then a moved root, then a fork.
local lsnips = fx .. "/fx-lua/luasnippets"
local before = child(layout("conv", { luasnippets = lsnips }), "fx-adopt")
H.ok("the conventional layout names its snippets", #before > 10 and before[1]:find('"collection":"fx-adopt"', 1, true),
  before[1])
H.eq("adopting a manifest with an id-less main entry keeps every identity",
  child(layout("adopt", { luasnippets = lsnips,
    ["snippet-collections.json"] = manifest({ { format = "lua", path = "luasnippets", label = "main" } }) }), "fx-adopt"),
  before)
H.eq("moving the root and updating path keeps every identity",
  child(layout("moved", { ["snippets/core"] = lsnips,
    ["snippet-collections.json"] = manifest({ { format = "lua", path = "snippets/core" } }) }), "fx-adopt"),
  before)
H.eq("a fork under another install name keeps them through the manifest name",
  child(layout("fork", { ["snippets/core"] = lsnips,
    ["snippet-collections.json"] = manifest({ { format = "lua", path = "snippets/core" } }, "fx-adopt") }),
    "fx-adopt-fork"),
  before)

-- VS Code: a package.json at the root adopts a manifest with path ".".
local vs_files = { ["package.json"] = fx .. "/fx-vscode/package.json", snippets = fx .. "/fx-vscode/snippets" }
local vs_before = child(layout("vsconv", vs_files), "fx-vs")
vs_files["snippet-collections.json"] = manifest({ { format = "vscode", path = "." } })
H.ok("the VS Code layout names its snippets", #vs_before > 5)
H.eq("a VS Code plugin adopting a manifest with path \".\" keeps every identity",
  child(layout("vsadopt", vs_files), "fx-vs"), vs_before)
-- Both formats at once (conventions: package.json at the root and
-- luasnippets/ as one main collection) adopting a manifest with one
-- id-less entry per format (review fix, 2026-12-15).
local both = { ["package.json"] = fx .. "/fx-vscode/package.json", snippets = fx .. "/fx-vscode/snippets",
  luasnippets = fx .. "/fx-lua/luasnippets" }
local both_before = child(layout("bothconv", both), "fx-both")
H.ok("the two-format layout names snippets of both", vim.iter(both_before):any(function(l) return l:find("snippets/markdown.json", 1, true) end)
  and vim.iter(both_before):any(function(l) return l:find('"file":"markdown.lua"', 1, true) end))
both["snippet-collections.json"] = manifest({ { format = "vscode", path = "." }, { format = "lua", path = "luasnippets" } })
H.eq("adopting a manifest with one id-less entry per format keeps every identity",
  child(layout("bothadopt", both), "fx-both"), both_before)
H.done()
