-- No policy file at all (policy_file = false; NoetherVim passes it under
-- NOETHERVIM_NO_USER, S20's snipdex half): nothing read, actions refused.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local L = require("l2")
vim.fn.mkdir(L.config, "p")
vim.fn.writefile({ '{"version":1,"records":[{"collection":"fx-vscode","file":"snippets/markdown.json","name":"Heading","state":"off"}]}' },
  L.policy_path)
require("luasnip").setup({ loaders_store_source = true })
require("corpus").stub_port(require("corpus").plugins())
local snipdex = require("snipdex")
snipdex.setup({ user_root = false, policy_file = false })
assert(snipdex.attach())
vim.keymap.set("i", "<C-k>", function() require("luasnip").expand() end)
L.buf("markdown")
H.eq("the file is not read", L.tab("fxh"), "# ")
local r = L.set({ collection = "fx-vscode", file = "snippets/markdown.json", name = "Heading" }, "off")
H.eq("actions are refused: no file", { r.saved, r.refused }, { false, "no_file" })
H.done()
