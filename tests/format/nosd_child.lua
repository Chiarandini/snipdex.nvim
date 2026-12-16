-- F-NOSD's child: LuaSnip alone on the runtimepath; snipdex absent.
local root = vim.env.SNIPDEX_NOSD_ROOT
local ok_sd = pcall(require, "snipdex")
local ls = require("luasnip")
ls.setup({})
require("luasnip.loaders.from_lua").load({ paths = { root } })
vim.keymap.set("i", "<C-k>", function() ls.expand() end)
local out = { ok_sd and "snipdex present" or "snipdex absent" }
for _, trig in ipairs(vim.split(vim.env.SNIPDEX_NOSD_TRIGS, ",")) do
  vim.cmd("enew!")
  vim.bo.filetype = "markdown"
  vim.api.nvim_feedkeys(vim.keycode("i" .. trig .. "<C-k><Esc>"), "tx", false)
  out[#out + 1] = vim.api.nvim_get_current_line()
  if ls.session.current_nodes[vim.api.nvim_get_current_buf()] then pcall(ls.unlink_current) end
end
io.stdout:write(table.concat(out, "|"))
os.exit(0)
