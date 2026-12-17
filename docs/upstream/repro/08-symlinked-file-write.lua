-- Repro: a snippet file that is a symlink inside the root (GNU stow
-- without folding links files, not directories). Saving it through the
-- link in Neovim does not reload it with the autocommand-provider.
vim.opt.rtp:prepend(vim.env.LUASNIP)
local ls = require("luasnip")
ls.setup({ update_events = "TextChanged" })
local root, store = vim.fn.tempname(), vim.fn.tempname()
vim.fn.mkdir(root, "p")
vim.fn.mkdir(store, "p")
vim.fn.writefile({ 'return { s("lnk", t("one")) }' }, store .. "/all.lua")
vim.uv.fs_symlink(store .. "/all.lua", root .. "/all.lua")
require("luasnip.loaders.from_lua").load({ paths = { root }, fs_event_providers = { autocmd = true, libuv = false } })
local function body()
  for _, s in ipairs(ls.get_snippets("all")) do
    if s.trigger == "lnk" and not s.invalidated then return s:get_docstring()[1] end
  end
end
print("before:", body())
vim.cmd("edit " .. root .. "/all.lua")
vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'return { s("lnk", t("two")) }' })
vim.cmd("write")
vim.wait(500)
print("after saving through the link:", body())
