-- I-STAB's child: load the corpus after a random amount of allocation (so
-- object addresses, and with them pairs() order, differ per process), then
-- print the identity dump.
local seed = vim.uv.hrtime() % 100000
math.randomseed(seed)
local junk = {}
for i = 1, math.random(1, 5000) do junk[i] = { i } end
local C = require("corpus")
local fts = vim.env.SNIPDEX_FTS
C.load(fts and fts ~= "" and vim.split(fts, ",") or nil)
io.stdout:write(table.concat(C.dump(), "\n") .. "\n")
os.exit(0)
