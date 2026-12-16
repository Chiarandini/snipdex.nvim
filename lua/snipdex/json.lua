--- snipdex's own JSON (design §9.3, §12.3): a pinned canonical writer, used
--- everywhere snipdex writes or hashes JSON, and a strict parser that keeps
--- each value's span, so a file's records and unknown members can be kept
--- as their own text.
---
--- Canonical form (format version 1):
--- - no insignificant whitespace;
--- - strings escape `"` `\` as `\"` `\\`, newline and tab as `\n` `\t`, and
---   every other control character (U+0000–U+001F, U+007F) as `\u00xx` with
---   lowercase hex; everything else, non-ASCII UTF-8 included, is written as
---   is (so `/` is never escaped);
--- - integers without a fraction; no other number forms;
--- - object keys in the order the caller gives (`M.object`), or sorted by
---   byte order (`M.encode` on a plain table).
local M = {}

--- The JSON `null`, as the parser returns it.
M.NULL = setmetatable({}, { __tostring = function() return "null" end })

--- An empty JSON object, written `{}` (an empty plain table is a list).
M.EMPTY_OBJECT = setmetatable({}, { __newindex = function() error("EMPTY_OBJECT is read-only") end })

--- A number that is not an integer, as the parser returns it.
---@class snipdex.JsonFloat
---@field raw string

local FLOAT_MT = { __tostring = function(t) return t.raw end }
local function float(raw) return setmetatable({ raw = raw }, FLOAT_MT) end
function M.is_float(v) return getmetatable(v) == FLOAT_MT end
--- A number written as given (a non-integer, or an integer too large to
--- be exact), never re-formatted.
M.number_as_written = float

local function escape_char(c)
  if c == '"' then return '\\"' end
  if c == "\\" then return "\\\\" end
  if c == "\n" then return "\\n" end
  if c == "\t" then return "\\t" end
  return ("\\u%04x"):format(c:byte())
end

--- A string, canonically.
---@param s string
---@return string
function M.string(s)
  return '"' .. s:gsub('[%c"\\]', escape_char) .. '"'
end

--- An integer, canonically. Errors on anything else.
---@param n number
---@return string
function M.integer(n)
  assert(type(n) == "number" and n == math.floor(n) and n > -2 ^ 53 and n < 2 ^ 53, "not an integer")
  return ("%d"):format(n)
end

local encode

--- An object with keys in the given order: `{ {key, value}, ... }`.
---@param pairs_list { [1]: string, [2]: any }[]
---@return string
function M.object(pairs_list)
  local parts = {}
  for _, kv in ipairs(pairs_list) do
    parts[#parts + 1] = M.string(kv[1]) .. ":" .. encode(kv[2])
  end
  return "{" .. table.concat(parts, ",") .. "}"
end

--- A Lua value, canonically: strings, integers, booleans, `M.NULL`, lists,
--- and tables with string keys (sorted by byte order).
---@param v any
---@return string
function encode(v)
  local t = type(v)
  if t == "string" then return M.string(v) end
  if t == "number" then return M.integer(v) end
  if t == "boolean" then return v and "true" or "false" end
  if v == M.NULL then return "null" end
  if v == M.EMPTY_OBJECT then return "{}" end
  assert(t == "table", "cannot encode " .. t)
  if M.is_float(v) then return v.raw end
  if vim.islist(v) then -- an empty table is a list
    local parts = {}
    for _, x in ipairs(v) do parts[#parts + 1] = encode(x) end
    return "[" .. table.concat(parts, ",") .. "]"
  end
  local keys = {}
  for k in pairs(v) do
    assert(type(k) == "string", "object keys must be strings")
    keys[#keys + 1] = k
  end
  table.sort(keys) -- Lua's string `<` is byte order (strcmp on bytes, no locale in LuaJIT)
  local list = {}
  for _, k in ipairs(keys) do list[#list + 1] = { k, v[k] } end
  return M.object(list)
end
M.encode = encode

--- Byte-order comparison, never `strcoll`.
---@param a string
---@param b string
---@return boolean
function M.byte_lt(a, b)
  local n = math.min(#a, #b)
  for i = 1, n do
    local x, y = a:byte(i), b:byte(i)
    if x ~= y then return x < y end
  end
  return #a < #b
end

-- Parser ------------------------------------------------------------------

local function perr(text, i, msg)
  local line, col = 1, 1
  for j = 1, math.min(i - 1, #text) do
    if text:byte(j) == 10 then line, col = line + 1, 1 else col = col + 1 end
  end
  return { msg = msg, pos = i, line = line, col = col }
end

local function skip_ws(text, i)
  local _, e = text:find("^[ \t\r\n]*", i)
  return e + 1
end

local ESC = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

local function utf8_char(cp)
  if cp < 0x80 then return string.char(cp) end
  if cp < 0x800 then return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40) end
  if cp < 0x10000 then
    return string.char(0xE0 + math.floor(cp / 0x1000), 0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
  end
  return string.char(0xF0 + math.floor(cp / 0x40000), 0x80 + math.floor(cp / 0x1000) % 0x40,
    0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
end

local parse_value

local function parse_string(text, i)
  -- text:sub(i, i) == '"'
  local buf, j = {}, i + 1
  while true do
    local c = text:sub(j, j)
    if c == "" then return nil, perr(text, i, "unterminated string") end
    if c == '"' then return table.concat(buf), j + 1 end
    if c == "\\" then
      local d = text:sub(j + 1, j + 1)
      if ESC[d] then
        buf[#buf + 1] = ESC[d]
        j = j + 2
      elseif d == "u" then
        local hex = text:sub(j + 2, j + 5)
        if not hex:match("^%x%x%x%x$") then return nil, perr(text, j, "bad \\u escape") end
        local cp = tonumber(hex, 16)
        j = j + 6
        if cp >= 0xD800 and cp <= 0xDBFF and text:sub(j, j + 1) == "\\u" then
          local lo = tonumber(text:sub(j + 2, j + 5), 16)
          if lo and lo >= 0xDC00 and lo <= 0xDFFF then
            cp = 0x10000 + (cp - 0xD800) * 0x400 + (lo - 0xDC00)
            j = j + 6
          end
        end
        buf[#buf + 1] = utf8_char(cp)
      else
        return nil, perr(text, j, "bad escape")
      end
    elseif c:byte() < 0x20 then
      return nil, perr(text, j, "control character in string")
    else
      local k = text:find('["\\%c]', j)
      if not k then return nil, perr(text, i, "unterminated string") end
      buf[#buf + 1] = text:sub(j, k - 1)
      j = k
    end
  end
end

--- A node: `{ kind, value, s, e }`, and `members` (`{ key, node }` in file
--- order) for objects, `items` for arrays. `value` is the decoded Lua value
--- (objects as plain tables; `dup = true` on an object with a repeated key).
function parse_value(text, i)
  i = skip_ws(text, i)
  local c = text:sub(i, i)
  if c == "{" then
    local node = { kind = "object", s = i, members = {}, value = {} }
    local j = skip_ws(text, i + 1)
    if text:sub(j, j) == "}" then node.e = j return node, j + 1 end
    while true do
      j = skip_ws(text, j)
      if text:sub(j, j) ~= '"' then return nil, perr(text, j, "expected a key") end
      local key, k = parse_string(text, j)
      if not key then return nil, k end
      local key_raw = text:sub(j, k - 1)
      k = skip_ws(text, k)
      if text:sub(k, k) ~= ":" then return nil, perr(text, k, "expected ':'") end
      local child, after = parse_value(text, k + 1)
      if not child then return nil, after end
      if node.value[key] ~= nil then node.dup = true end
      node.value[key] = child.value
      node.members[#node.members + 1] = { key = key, key_raw = key_raw, node = child }
      after = skip_ws(text, after)
      local d = text:sub(after, after)
      if d == "," then
        j = after + 1
      elseif d == "}" then
        node.e = after
        return node, after + 1
      else
        return nil, perr(text, after, "expected ',' or '}'")
      end
    end
  elseif c == "[" then
    local node = { kind = "array", s = i, items = {}, value = {} }
    local j = skip_ws(text, i + 1)
    if text:sub(j, j) == "]" then node.e = j return node, j + 1 end
    while true do
      local child, after = parse_value(text, j)
      if not child then return nil, after end
      node.items[#node.items + 1] = child
      node.value[#node.value + 1] = child.value
      after = skip_ws(text, after)
      local d = text:sub(after, after)
      if d == "," then
        j = after + 1
      elseif d == "]" then
        node.e = after
        return node, after + 1
      else
        return nil, perr(text, after, "expected ',' or ']'")
      end
    end
  elseif c == '"' then
    local v, after = parse_string(text, i)
    if not v then return nil, after end
    return { kind = "string", value = v, s = i, e = after - 1 }, after
  elseif c == "-" or c:match("%d") then
    -- -? (0 | [1-9][0-9]*) (. [0-9]+)? ([eE] [-+]? [0-9]+)?
    local j = i
    if text:sub(j, j) == "-" then j = j + 1 end
    local int = text:match("^0", j) or text:match("^[1-9]%d*", j)
    if not int then return nil, perr(text, i, "bad number") end
    j = j + #int
    local frac = text:match("^%.%d+", j)
    if text:sub(j, j) == "." and not frac then return nil, perr(text, j, "bad number") end
    j = j + (frac and #frac or 0)
    local exp = text:match("^[eE][-+]?%d+", j)
    if text:sub(j, j):match("[eE]") and not exp then return nil, perr(text, j, "bad number") end
    j = j + (exp and #exp or 0)
    local raw = text:sub(i, j - 1)
    local after = j
    -- An integer only when exact (below 2^53); anything else is kept as written.
    if raw:match("^-?%d+$") and #raw <= 16 and math.abs(tonumber(raw) or 0) < 2 ^ 53 then
      return { kind = "integer", value = tonumber(raw), s = i, e = after - 1 }, after
    end
    return { kind = "float", value = float(raw), s = i, e = after - 1 }, after
  elseif text:sub(i, i + 3) == "true" then
    return { kind = "boolean", value = true, s = i, e = i + 3 }, i + 4
  elseif text:sub(i, i + 4) == "false" then
    return { kind = "boolean", value = false, s = i, e = i + 4 }, i + 5
  elseif text:sub(i, i + 3) == "null" then
    return { kind = "null", value = M.NULL, s = i, e = i + 3 }, i + 4
  end
  return nil, perr(text, i, c == "" and "unexpected end" or ("unexpected " .. c))
end

--- Parse a whole document strictly. Returns the root node, or nil and
--- `{ msg, pos, line, col }`.
---@param text string
---@return table? node, table? err
function M.parse(text)
  local node, after = parse_value(text, 1)
  if not node then return nil, after end
  after = skip_ws(text, after)
  if after <= #text then return nil, perr(text, after, "trailing characters") end
  return node
end

--- A value's text with insignificant whitespace removed, strings untouched.
---@param text string
---@param node table
---@return string
function M.minify(text, node)
  local raw = text:sub(node.s, node.e)
  if node.kind ~= "object" and node.kind ~= "array" then return raw end
  local out, i, n = {}, 1, #raw
  while i <= n do
    local c = raw:sub(i, i)
    if c == '"' then
      local j = i + 1
      while j <= n do
        local d = raw:sub(j, j)
        if d == "\\" then j = j + 2
        elseif d == '"' then break
        else j = j + 1 end
      end
      out[#out + 1] = raw:sub(i, j)
      i = j + 1
    elseif c:match("[ \t\r\n]") then
      i = i + 1
    else
      out[#out + 1] = c
      i = i + 1
    end
  end
  return table.concat(out)
end

return M
