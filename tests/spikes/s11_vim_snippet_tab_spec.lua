-- Spike S11 (design §15.7): with blink.cmp's buffer-local <Tab>
-- (snippet_forward, fallback) and NoetherVim's LuaSnip overrides, a
-- vim.snippet session started by someone else still jumps on Tab, through
-- blink's fallback to Neovim's own mapping.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
H.skip_unless(T.blink, "blink.cmp not installed")
require("luasnip").setup({})
require("blink.cmp").setup({
  fuzzy = { implementation = "lua" },
  keymap = { preset = "none", ["<Tab>"] = { "snippet_forward", "fallback" }, ["<S-Tab>"] = { "snippet_backward", "fallback" } },
  sources = { default = { "snippets" } },
  completion = { menu = { auto_show = false } },
  snippets = {
    preset = "luasnip",
    active = function(filter)
      local ls = require("luasnip")
      if filter and filter.direction then
        if filter.direction == 1 then return ls.expand_or_locally_jumpable() end
        return ls.locally_jumpable(filter.direction)
      end
      return ls.expand_or_locally_jumpable()
    end,
    jump = function(direction)
      local ls = require("luasnip")
      if direction == 1 then return ls.expand_or_jump() end
      return ls.locally_jumpable(direction) and ls.jump(direction)
    end,
  },
})
vim.cmd("enew")
H.feed("i<Cmd>lua vim.snippet.expand('a${1}b${2}c')<CR>X<Tab>Y<Esc>")
vim.wait(100)
H.eq("Tab jumps a vim.snippet session", vim.api.nvim_buf_get_lines(0, 0, 1, false)[1], "aXbYc")
-- blink applies its buffer keymaps on the first InsertEnter; check after it.
H.feed("i<Cmd>lua _G.tabmap = vim.fn.maparg('<Tab>', 'i', false, true)<CR><Esc>")
H.ok("blink's buffer-local Tab is active in Insert mode", _G.tabmap and _G.tabmap.buffer == 1 and
  (_G.tabmap.desc or ""):find("blink", 1, true), _G.tabmap and _G.tabmap.desc)
vim.api.nvim_buf_set_lines(0, 0, -1, false, { "" })
H.feed("ifoo<Tab>bar<Esc>")
H.eq("a plain Tab still inserts a tab", vim.api.nvim_buf_get_lines(0, 0, 1, false)[1], "foo\tbar")
H.done()
