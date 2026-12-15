-- Spike S2 (design §7.5): a JSON entry's line found by scanning for its
-- key at depth one. Checked over every friendly-snippets entry, plus JSONC.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
H.skip_unless(vim.uv.fs_stat(T.friendly), "friendly-snippets missing: bash tests/deps.sh")

-- The scanner: tracks strings (with escapes), comments and depth.
local function key_lines(text)
  local out, depth, line, i, n = {}, 0, 1, 1, #text
  local last, last_line, last_depth
  while i <= n do
    local c = text:sub(i, i)
    if c == "\n" then line = line + 1
    elseif c == '"' then
      local j, buf = i + 1, {}
      while j <= n do
        local d = text:sub(j, j)
        if d == "\\" then buf[#buf + 1] = text:sub(j, j + 1); j = j + 2
        elseif d == '"' then break
        else if d == "\n" then line = line + 1 end; buf[#buf + 1] = d; j = j + 1 end
      end
      last, last_line, last_depth = table.concat(buf), line, depth
      i = j
    elseif c == "/" and text:sub(i + 1, i + 1) == "/" then
      i = (text:find("\n", i, true) or n + 1) - 1
    elseif c == "/" and text:sub(i + 1, i + 1) == "*" then
      local e = text:find("*/", i + 2, true) or n
      for _ in text:sub(i, e):gmatch("\n") do line = line + 1 end
      i = e + 1
    elseif c == "{" or c == "[" then depth = depth + 1
    elseif c == "}" or c == "]" then depth = depth - 1
    elseif c == ":" and last_depth == 1 and depth == 1 and last then
      local ok, key = pcall(vim.json.decode, '"' .. last .. '"')
      key = ok and key or last
      out[key] = out[key] or {}
      table.insert(out[key], last_line)
      last = nil
    elseif not c:match("%s") then last = nil end
    i = i + 1
  end
  return out
end

local files = vim.fn.globpath(T.friendly .. "/snippets", "**/*.json", false, true)
local entries, missing, wrong, scan_ns = 0, 0, 0, 0
for _, f in ipairs(files) do
  local text = table.concat(vim.fn.readfile(f), "\n")
  local t0 = vim.uv.hrtime()
  local lines = key_lines(text)
  scan_ns = scan_ns + (vim.uv.hrtime() - t0)
  local ok, data = pcall(vim.json.decode, text)
  if ok and type(data) == "table" then
    local raw = vim.split(text, "\n", { plain = true })
    for key in pairs(data) do
      entries = entries + 1
      local l = lines[key]
      if not l then missing = missing + 1
      elseif not raw[l[1]]:find(key, 1, true) and not raw[l[1]]:find(vim.json.encode(key):sub(2, -2), 1, true) then
        wrong = wrong + 1
      end
    end
  end
end
H.eq("friendly-snippets entries", entries, 6343)
H.eq("entries whose line was not found", missing, 0)
H.eq("entries found on a line without their key", wrong, 0)
H.note("%d files scanned in %.1f ms", #files, scan_ns / 1e6)

local jc = key_lines(table.concat(vim.fn.readfile(T.fixtures .. "/fx-vscode/snippets/lua.jsonc"), "\n"))
H.ok("JSONC: the key after comments is found on its line", jc["Function"] and jc["Function"][1] == 4,
  vim.inspect(jc))
H.done()
