--- JSON as VS Code writes it (comments, trailing commas), and the line of
--- each top-level key (design §7.5, verified as spike S2).
local M = {}

-- Walk `text`, copying strings verbatim and handing every other character
-- to `other(c, i)`, which returns what to emit and the next index.
local function walk(text, other)
  local out, i, n = {}, 1, #text
  while i <= n do
    local c = text:sub(i, i)
    if c == '"' then
      local j = i + 1
      while j <= n do
        local d = text:sub(j, j)
        if d == "\\" then j = j + 2
        elseif d == '"' then break
        else j = j + 1 end
      end
      out[#out + 1] = text:sub(i, j)
      i = j + 1
    else
      local emit, next_i = other(c, i)
      out[#out + 1] = emit
      i = next_i
    end
  end
  return table.concat(out)
end

--- Strip `//` and `/* */` comments, then trailing commas, never touching
--- the inside of a string. A block comment keeps its newlines, so line
--- numbers survive.
---@param text string
---@return string
function M.strip(text)
  local n = #text
  local no_comments = walk(text, function(c, i)
    if c == "/" and text:sub(i + 1, i + 1) == "/" then
      return "", (text:find("\n", i, true) or n + 1)
    elseif c == "/" and text:sub(i + 1, i + 1) == "*" then
      local e = text:find("*/", i + 2, true) or n
      return (text:sub(i, e + 1):gsub("[^\n]", "")), e + 2
    end
    return c, i + 1
  end)
  local t = no_comments
  return walk(t, function(c, i)
    if c == "," then
      local nxt = t:find("%S", i + 1)
      if nxt and (t:sub(nxt, nxt) == "}" or t:sub(nxt, nxt) == "]") then return "", i + 1 end
    end
    return c, i + 1
  end)
end

--- Decode JSON or JSONC. nil plus a message on failure.
---@param text string
---@return any?, string?
function M.decode(text)
  local ok, res = pcall(vim.json.decode, M.strip(text))
  if ok then return res end
  return nil, tostring(res)
end

--- Read and decode a file.
---@param path string
---@return any?, string?
function M.read(path)
  local ok, lines = pcall(vim.fn.readfile, path)
  if not ok then return nil, "cannot read " .. path end
  return M.decode(table.concat(lines, "\n"))
end

--- The line of every key of the top-level object: `{ [key] = { line, ... } }`.
---@param text string
---@return table<string, integer[]>
function M.key_lines(text)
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

return M
