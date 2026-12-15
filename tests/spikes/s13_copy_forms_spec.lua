-- Spike S13 (design §12.1): a JSON original copied into a Lua file as
-- parse(ctx, body, { trim_empty = false, dedent = false }) (or ms(...) over
-- several prefixes) expands to exactly the original's text; the long string
-- holding the body compiles for every friendly-snippets body.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local ls = require("luasnip")
ls.setup({ loaders_store_source = true })
local parse = require("luasnip").parser.parse_snippet
local ms = require("luasnip").multi_snippet
H.ok("LuaSnip's public names exist", type(parse) == "function" and type(ms) == "function")

-- The long-string rule: the body first sanitised as LuaSnip's parser does
-- (every \r removed, util/parser/init.lua:36; a long string would turn a
-- lone \r into \n), then the level chosen over body .. "]", with one extra
-- leading newline.
local function sanitize(body) return (body:gsub("\r", "")) end
local function long_string(body)
  body = sanitize(body)
  local s, level = body .. "]", 0
  while s:find("]" .. ("="):rep(level) .. "]", 1, true) do level = level + 1 end
  local eq = ("="):rep(level)
  return "[" .. eq .. "[\n" .. body .. "]" .. eq .. "]"
end
local function roundtrip(body)
  local f = loadstring("return " .. long_string(body))
  return f and f() == sanitize(body)
end

-- Every friendly body compiles and round-trips.
local bad, total = 0, 0
if vim.uv.fs_stat(T.friendly) then
  for _, f in ipairs(vim.fn.globpath(T.friendly .. "/snippets", "**/*.json", false, true)) do
    local ok, data = pcall(vim.json.decode, table.concat(vim.fn.readfile(f), "\n"))
    for _, e in pairs(ok and data or {}) do
      local body = type(e.body) == "table" and table.concat(e.body, "\n") or tostring(e.body)
      total = total + 1
      if not roundtrip(body) then bad = bad + 1 end
    end
  end
end
H.eq("friendly bodies that fail the long-string round trip (of " .. total .. ")", bad, 0)

-- Expansion fidelity: original against copy.
local function expand(snip)
  vim.cmd("enew!")
  ls.snip_expand(snip)
  local text = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  if ls.session.current_nodes[vim.api.nvim_get_current_buf()] then pcall(ls.unlink_current) end
  return text
end
require("luasnip.loaders.from_vscode").load({ paths = { T.fixtures .. "/fx-vscode" }, include = { "markdown" } })
local data = vim.json.decode(table.concat(vim.fn.readfile(T.fixtures .. "/fx-vscode/snippets/markdown.json"), "\n"))
for _, key in ipairs({ "Leading newline", "Trailing empty line", "Brackets", "Ends in bracket", "Heading" }) do
  local e = data[key]
  local body = type(e.body) == "table" and table.concat(e.body, "\n") or e.body
  local original
  for _, s in ipairs(ls.get_snippets("markdown")) do if s.name == key then original = s end end
  local chunk = ("local parse = ...; return parse({ trig = %q, name = %q }, %s, { trim_empty = false, dedent = false })")
    :format(e.prefix, key, long_string(body))
  local copy = loadstring(chunk)(parse)
  H.eq("copy of " .. key .. " expands exactly as the original", expand(copy), expand(original))
end

-- Several prefixes: ms over a parsed body; both aliases expand.
local e = data["Bold text"]
local chunk = ("local ms, parse = ...; return ms({ { trig = %q }, { trig = %q }, common = { name = %q } }, parse(nil, %s, { trim_empty = false, dedent = false }))")
  :format(e.prefix[1], e.prefix[2], "Bold text", long_string(e.body))
local m = loadstring(chunk)(ms, parse)
ls.add_snippets("markdown", { m }, { key = "fx-copy" })
local aliases = 0
for _, s in ipairs(ls.get_snippets("markdown")) do
  if (s.trigger == "fxbold" or s.trigger == "fxb") and s.name == "Bold text" and expand(s) == "****" then aliases = aliases + 1 end
end
H.ok("an ms copy's aliases both expand", aliases >= 2, aliases)
H.done()
