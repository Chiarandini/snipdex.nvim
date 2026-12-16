--- Hashes of originals (design §12.3), scheme `snipdex1`: what a copy's link
--- stores so a changed original reads `expired` and a reformatted one does
--- not. Format version 1: pinned by F-HASH's golden vectors.
---
--- A Lua original: the call's tokens under LuaJIT 2.1's lexer, joined by
--- single spaces, with comments and whitespace dropped, each string token
--- replaced by the canonical JSON of its decoded value, `f"s"` and `f{…}`
--- written `f("s")` and `f({…})`, a `;` table separator written `,`, a
--- trailing separator before `}` dropped, and numbers as written.
---
--- A JSON original: the entry in canonical JSON, keys sorted, `prefix`
--- always an array, `body` always an array of lines, `description` a string
--- or absent, `luasnip` with sorted keys.
local J = require("snipdex.json")

local M = {}

M.TAG = "snipdex1:sha256:"

local KEYWORDS = {}
for _, k in ipairs({ "and", "break", "do", "else", "elseif", "end", "false", "for", "function", "goto", "if",
  "in", "local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while" }) do
  KEYWORDS[k] = true
end
M.KEYWORDS = KEYWORDS

local function utf8_char(cp)
  if cp < 0x80 then return string.char(cp) end
  if cp < 0x800 then return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40) end
  if cp < 0x10000 then
    return string.char(0xE0 + math.floor(cp / 0x1000), 0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
  end
  return string.char(0xF0 + math.floor(cp / 0x40000), 0x80 + math.floor(cp / 0x1000) % 0x40,
    0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
end

local SIMPLE = { a = "\a", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", v = "\v", ["\\"] = "\\", ['"'] = '"', ["'"] = "'" }

-- A long bracket's level at `i` (`[`, then `=`*, then `[`), or nil.
local function long_open(src, i)
  local eq = src:match("^%[(=*)%[", i)
  return eq and #eq or nil
end

-- Skip one newline sequence (\n, \r, \r\n, \n\r) at `i`; the index after it.
local function skip_newline(src, i)
  local c, d = src:sub(i, i), src:sub(i + 1, i + 1)
  if (c == "\n" and d == "\r") or (c == "\r" and d == "\n") then return i + 2 end
  return i + 1
end

-- A long string or comment body from `i` (just past the opening bracket):
-- the decoded content and the index after the closing bracket.
local function long_body(src, i, level)
  local close = "]" .. ("="):rep(level) .. "]"
  local j = src:find(close, i, true)
  local raw = src:sub(i, (j or #src + 1) - 1)
  -- The first newline is dropped; every newline sequence becomes \n, read
  -- left to right as LuaJIT reads them (\r\n and \n\r are one, \r\n\r is
  -- two).
  local k = 1
  if raw:sub(1, 1) == "\n" or raw:sub(1, 1) == "\r" then k = skip_newline(raw, 1) end
  local out = {}
  while k <= #raw do
    local c = raw:sub(k, k)
    if c == "\n" or c == "\r" then
      out[#out + 1] = "\n"
      k = skip_newline(raw, k)
    else
      local e = raw:find("[\n\r]", k) or (#raw + 1)
      out[#out + 1] = raw:sub(k, e - 1)
      k = e
    end
  end
  return table.concat(out), j and (j + #close) or (#src + 1)
end

-- A short string from `i` (at its quote): the decoded value and the index after.
local function short_string(src, i)
  local q = src:sub(i, i)
  local buf, j, n = {}, i + 1, #src
  while j <= n do
    local c = src:sub(j, j)
    if c == q then return table.concat(buf), j + 1 end
    if c == "\\" then
      local d = src:sub(j + 1, j + 1)
      if SIMPLE[d] then
        buf[#buf + 1] = SIMPLE[d]
        j = j + 2
      elseif d == "\n" or d == "\r" then
        buf[#buf + 1] = "\n"
        j = skip_newline(src, j + 1)
      elseif d == "x" then
        buf[#buf + 1] = string.char(tonumber(src:sub(j + 2, j + 3), 16) or 0) --[[@as integer]]
        j = j + 4
      elseif d == "z" then
        j = j + 2
        local _, e = src:find("^[ \t\n\r\v\f]*", j)
        j = e + 1
      elseif d == "u" then
        local hex, e = src:match("^{(%x+)}()", j + 2)
        buf[#buf + 1] = utf8_char(tonumber(hex or "0", 16))
        j = e or (j + 2)
      elseif d:match("%d") then
        local digits = src:match("^%d%d?%d?", j + 1) or "0"
        buf[#buf + 1] = string.char(math.min(tonumber(digits) or 0, 255))
        j = j + 1 + #digits
      else
        buf[#buf + 1] = d
        j = j + 2
      end
    else
      local k = src:find("[\\" .. q .. "]", j)
      if not k then
        buf[#buf + 1] = src:sub(j)
        return table.concat(buf), n + 1
      end
      buf[#buf + 1] = src:sub(j, k - 1)
      j = k
    end
  end
  return table.concat(buf), n + 1
end

local OPS3 = { ["..."] = true }
local OPS2 = { [".."] = true, ["=="] = true, ["~="] = true, ["<="] = true, [">="] = true, ["::"] = true }

--- LuaJIT's tokens of `src`: `{ kind, text }` where kind is "name",
--- "keyword", "number", "string" (text decoded) or "op".
---@param src string
---@return { kind: string, text: string }[]
function M.tokens(src)
  local out, i, n = {}, 1, #src
  while i <= n do
    local c = src:sub(i, i)
    if c:match("[ \t\n\r\v\f]") then
      i = i + 1
    elseif src:sub(i, i + 1) == "--" then
      local lvl = long_open(src, i + 2)
      if lvl then
        local _, after = long_body(src, i + 4 + lvl, lvl)
        i = after
      else
        i = (src:find("[\n\r]", i) or n + 1)
      end
    elseif c:match("[%a_\128-\255]") then
      local word = src:match("^[%w_\128-\255]+", i)
      out[#out + 1] = { kind = KEYWORDS[word] and "keyword" or "name", text = word }
      i = i + #word
    elseif c:match("%d") or (c == "." and src:sub(i + 1, i + 1):match("%d")) then
      local j = i
      while j <= n do
        local d = src:sub(j, j)
        if d:match("[%w_.]") then
          j = j + 1
        elseif (d == "+" or d == "-") and (
            (src:sub(j - 1, j - 1):match("[eE]") and not src:sub(i, i + 1):match("^0[xX]"))
            or src:sub(j - 1, j - 1):match("[pP]")) then
          j = j + 1
        else
          break
        end
      end
      out[#out + 1] = { kind = "number", text = src:sub(i, j - 1) }
      i = j
    elseif c == '"' or c == "'" then
      local v, after = short_string(src, i)
      out[#out + 1] = { kind = "string", text = v }
      i = after
    elseif c == "[" and long_open(src, i) then
      local lvl = long_open(src, i)
      local v, after = long_body(src, i + 2 + lvl, lvl)
      out[#out + 1] = { kind = "string", text = v }
      i = after
    else
      local three, two = src:sub(i, i + 2), src:sub(i, i + 1)
      local op = OPS3[three] and three or OPS2[two] and two or c
      out[#out + 1] = { kind = "op", text = op }
      i = i + #op
    end
  end
  return out
end

local OPENS_BLOCK = { ["function"] = true, ["do"] = true, ["if"] = true, ["repeat"] = true }

--- The normalised token text a Lua original is hashed over.
---@param src string
---@return string
function M.lua_text(src)
  local toks = M.tokens(src)
  local out, stack = {}, {}
  local prev -- the previous source token
  local function callable(p)
    return p and (p.kind == "name" or (p.kind == "op" and (p.text == ")" or p.text == "]")))
  end
  for _, t in ipairs(toks) do
    local top = stack[#stack]
    if t.kind == "string" then
      if callable(prev) then
        out[#out + 1] = "("
        out[#out + 1] = J.string(t.text)
        out[#out + 1] = ")"
        prev = { kind = "op", text = ")" }
      else
        out[#out + 1] = J.string(t.text)
        prev = t
      end
    elseif t.kind == "op" and t.text == "{" then
      if callable(prev) then
        out[#out + 1] = "("
        stack[#stack + 1] = "{call"
      else
        stack[#stack + 1] = "{"
      end
      out[#out + 1] = "{"
      prev = t
    elseif t.kind == "op" and t.text == "}" then
      if out[#out] == "," then out[#out] = nil end -- a trailing separator
      local closed = table.remove(stack)
      out[#out + 1] = "}"
      if closed == "{call" then
        out[#out + 1] = ")"
        prev = { kind = "op", text = ")" }
      else
        prev = t
      end
    elseif t.kind == "op" and (t.text == "(" or t.text == "[") then
      stack[#stack + 1] = t.text
      out[#out + 1] = t.text
      prev = t
    elseif t.kind == "op" and (t.text == ")" or t.text == "]") then
      table.remove(stack)
      out[#out + 1] = t.text
      prev = t
    elseif t.kind == "op" and t.text == ";" then
      out[#out + 1] = (top == "{" or top == "{call") and "," or ";"
      prev = t
    elseif t.kind == "keyword" and OPENS_BLOCK[t.text] then
      stack[#stack + 1] = "block"
      out[#out + 1] = t.text
      prev = t
    elseif t.kind == "keyword" and (t.text == "end" or t.text == "until") then
      table.remove(stack)
      out[#out + 1] = t.text
      prev = t
    else
      out[#out + 1] = t.text
      prev = t
    end
  end
  return table.concat(out, " ")
end

--- The `snipdex1` hash of a Lua original's call text.
---@param src string
---@return string
function M.lua(src)
  return M.TAG .. vim.fn.sha256(M.lua_text(src))
end

-- A decoded JSON value as snipdex's writer takes it: vim.NIL as null,
-- non-integer numbers kept in their shortest exact form.
local function plain(v)
  if v == vim.NIL then return J.NULL end
  -- A non-integer, or an integer beyond 2^53, in its shortest exact form.
  if type(v) == "number" and (v ~= math.floor(v) or math.abs(v) >= 2 ^ 53) then
    local node = J.parse(("%.17g"):format(v))
    return node and node.value or v
  end
  -- vim.json marks an empty JSON object; it stays an object, never a list.
  if type(v) == "table" and next(v) == nil and getmetatable(v) == vim._empty_dict_mt then return J.EMPTY_OBJECT end
  if type(v) == "table" then
    local out = {}
    for k, x in pairs(v) do out[k] = plain(x) end
    return out
  end
  return v
end

local function lines_of(v)
  if type(v) == "table" then v = table.concat(vim.tbl_map(tostring, v), "\n") end
  return vim.split(tostring(v or ""), "\n", { plain = true })
end

--- A JSON entry in canonical form (§12.3).
---@param entry table
---@return string
function M.json_text(entry)
  local e = plain(entry)
  local p = e.prefix
  e.prefix = type(p) == "table" and p or { p }
  e.body = lines_of(e.body)
  local d = e.description
  if type(d) == "table" and d ~= J.NULL then e.description = table.concat(d --[[@as string[] ]], "\n") end
  if e.description == J.NULL then e.description = nil end
  return J.encode(e)
end

--- The `snipdex1` hash of a JSON original's entry.
---@param entry table
---@return string
function M.json(entry)
  return M.TAG .. vim.fn.sha256(M.json_text(entry))
end

--- The scheme a stored hash uses, or nil for one snipdex does not know
--- (such a copy reads `untracked`, never `expired`).
---@param h string?
---@return string?
function M.scheme(h)
  local hex = type(h) == "string" and h:match("^snipdex1:sha256:([0-9a-f]+)$")
  if hex and #hex == 64 then return "snipdex1" end
end

return M
