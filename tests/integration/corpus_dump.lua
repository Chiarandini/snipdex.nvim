-- I-STAB's child: load the corpus after a random amount of allocation (so
-- object addresses, and with them pairs() order, differ per process), then
-- print the identity dump.
local seed = vim.uv.hrtime() % 100000
math.randomseed(seed)
local junk = {}
for i = 1, math.random(1, 5000) do junk[i] = { i } end
local C = require("corpus")
if vim.env.SNIPDEX_FULL == "1" then
  local ok, why = C.load_full()
  if not ok then
    io.stderr:write(why .. "\n")
    os.exit(3)
  end
else
  local fts = vim.env.SNIPDEX_FTS
  C.load(fts and fts ~= "" and vim.split(fts, ",") or nil)
end
if vim.env.SNIPDEX_ORDER_PROBE == "1" then
  for _, s in ipairs(require("luasnip").get_snippets("markdown")) do
    if s.trigger == "fxdate" and require("snipdex.intake").alive(s) then
      io.stderr:write(rawget(s, "_expandable") and "markdown-duplicate" or "markdown-original")
    end
  end
end
io.stdout:write(table.concat(C.dump(), "\n") .. "\n")
os.exit(0)
