-- Boots Neovim for snipdex's specs: LuaSnip and blink.cmp from the usual
-- lazy.nvim locations (LUASNIP_DIR / BLINK_DIR override), this checkout,
-- and the test helpers. Nothing of the user's config is loaded (--clean).
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")

local function find(env, rel)
  if vim.env[env] and vim.env[env] ~= "" then return vim.env[env] end
  for _, appname in ipairs({ "nvim", "noethervim" }) do
    local p = vim.fn.expand("~/.local/share/" .. appname .. "/lazy/" .. rel)
    if vim.uv.fs_stat(p) then return p end
  end
end

local luasnip = find("LUASNIP_DIR", "LuaSnip")
assert(luasnip, "LuaSnip not found; set LUASNIP_DIR")
local blink = find("BLINK_DIR", "blink.cmp")

vim.opt.rtp:prepend(luasnip)
if blink then vim.opt.rtp:prepend(blink) end
vim.opt.rtp:prepend(root)
package.path = root .. "/tests/?.lua;" .. package.path
vim.opt.swapfile = false
vim.o.showmode = false -- no "-- INSERT --" in spec output

_G.SNIPDEX_TEST = {
  root = root,
  luasnip = luasnip,
  blink = blink,
  fixtures = root .. "/tests/fixtures",
  friendly = root .. "/tests/.deps/friendly-snippets",
  noethervim_tex = vim.env.NOETHERVIM_TEX_DIR or vim.fn.expand("~/git/NoetherVim-tex"),
  tmp = vim.env.SNIPDEX_TMP or vim.fn.tempname(),
}
