-- Golden (design S45, Phase 0): NoetherVim-tex's snippets as they expand
-- today, with VimTeX deciding prose and maths. Typed through real keys, so
-- autosnippets fire as you type. SNIPDEX_RECORD=1 records the outputs into
-- tests/goldens/noethervim_tex.json; every other run compares against it.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local tex = T.noethervim_tex
local vimtex
for _, app in ipairs({ "nvim", "noethervim" }) do
  local p = vim.fn.expand("~/.local/share/" .. app .. "/lazy/vimtex")
  if vim.uv.fs_stat(p) then vimtex = p break end
end
H.skip_unless(vim.uv.fs_stat(tex .. "/LuaSnip") and vimtex, "NoetherVim-tex or VimTeX missing")
vim.opt.rtp:prepend(vimtex); vim.opt.rtp:append(vimtex .. "/after"); vim.opt.rtp:prepend(tex)
package.path = tex .. "/lua/?.lua;" .. tex .. "/lua/?/init.lua;" .. package.path
vim.g.vimtex_view_automatic = 0
vim.g.vimtex_compiler_enabled = 0
vim.cmd("filetype plugin indent on")
vim.cmd("syntax on")
local ls = require("luasnip")
ls.setup({ enable_autosnippets = true, update_events = "TextChanged,TextChangedI", store_selection_keys = "<Tab>" })
require("luasnip.loaders.from_lua").load({ paths = {
  tex .. "/LuaSnip", tex .. "/snippets/acronyms", tex .. "/snippets/conventions" } })
vim.keymap.set({ "i", "s" }, "<C-k>", function() ls.expand() end)
vim.keymap.set({ "i", "s" }, "<C-l>", function() if ls.choice_active() then ls.change_choice(1) end end)

local file = T.tmp .. "/golden.tex"
local function run(body, keys)
  vim.fn.writefile(vim.list_extend({ "\\documentclass{article}", "\\begin{document}" },
    vim.list_extend(vim.deepcopy(body.lines), { "\\end{document}" })), file)
  vim.cmd("silent! %bwipeout!")
  vim.cmd("edit " .. file)
  vim.api.nvim_win_set_cursor(0, { body.row + 2, body.col })
  H.feed(keys)
  vim.cmd("stopinsert")
  local lines = vim.api.nvim_buf_get_lines(0, 2, -2, false)
  if ls.session.current_nodes[vim.api.nvim_get_current_buf()] then pcall(ls.unlink_current) end
  return lines
end

local prose = { lines = { "Hence " }, row = 1, col = 5 } -- cursor at end of "Hence "
local maths = { lines = { "$x $" }, row = 1, col = 2 }    -- cursor after "x" inside $…$
local start = { lines = { "" }, row = 1, col = 0 }        -- an empty line
local cases = {
  { "prose: wlog", prose, "a wlog " },
  { "prose: tfae", prose, "a tfae " },
  { "prose: iff", prose, "a iff " },
  { "prose: wrt", prose, "a wrt " },
  { "prose: mm opens inline maths", prose, "a mm" },
  { "maths: iff", maths, "a iff " },
  { "maths: // fraction", maths, "a //a" },
  { "maths: ^^ superscript", maths, "a ^^2" },
  { "maths: __ subscript", maths, "a __2" },
  { "maths: -> arrow", maths, "a ->" },
  { "maths: cc", maths, "a cc" },
  { "maths: == ", maths, "a ==" },
  { "maths: intinf", maths, "a intinf" },
  { "maths: {{ set, first choice", maths, "a {{" },
  { "maths: {{ set, second choice", maths, "a {{<C-l>" },
  { "maths: ff fraction (Tab)", maths, "a ff<C-k>" },
  { "maths: FF pattern (Tab)", maths, "a FF<C-k>" },
  { "maths: exp pattern (Tab)", maths, "a exp<C-k>" },
  { "line start: :center catch-all environment", start, "i:center<C-k>" },
  { "line start: :thm theorem (conventions)", start, "i:thm Name<C-k>" },
  { "line start: EIT itemize", start, "iEIT" },
  { "line start: ENV environment", start, "iENV" },
  { "line start: PART", start, "iPART" },
}

local golden_path = T.root .. "/tests/goldens/noethervim_tex.json"
local got = {}
for _, c in ipairs(cases) do got[c[1]] = run(c[2], c[3]) end

if vim.env.SNIPDEX_RECORD == "1" then
  local rev = vim.trim(vim.fn.system({ "git", "-C", tex, "rev-parse", "--short", "HEAD" }))
  local names = vim.tbl_map(function(c) return c[1] end, cases)
  local out = { '{', ('  "_noethervim_tex": %s,'):format(vim.json.encode(rev)) }
  for i, n in ipairs(names) do
    out[#out + 1] = ("  %s: %s%s"):format(vim.json.encode(n), vim.json.encode(got[n]), i < #names and "," or "")
  end
  out[#out + 1] = "}"
  vim.fn.writefile(out, golden_path)
  H.note("recorded %d goldens at NoetherVim-tex %s", #names, rev)
  for _, n in ipairs(names) do H.note("%-45s %s", n, table.concat(got[n], " | ")) end
  H.done()
end

H.skip_unless(vim.uv.fs_stat(golden_path), "no goldens yet: run with SNIPDEX_RECORD=1")
local want = vim.json.decode(table.concat(vim.fn.readfile(golden_path), "\n"))
for _, c in ipairs(cases) do H.eq(c[1], got[c[1]], want[c[1]]) end
H.done()
