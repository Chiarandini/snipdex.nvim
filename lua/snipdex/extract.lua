--- Copies as text (design §12.1): an original's source, a copy's text, and
--- edits to a copy file's buffer (insert, restore, acknowledge, unlink).
---
--- Lua originals are found with Neovim's bundled Lua parser, as NoetherVim's
--- copy.lua found them: LuaSnip records the line of the snippet's call; the
--- call is the outermost call that is an entry of a table (so a `t("x")`
--- nested in it never counts, and a helper that builds one is taken whole).
--- The top-level locals it uses come with it.
local M = {}

---@alias snipdex.Node any

---@param src string
---@return snipdex.Node
function M.parse(src)
  return vim.treesitter.get_string_parser(src, "lua"):parse()[1]:root()
end

local function text(node, src) return vim.treesitter.get_node_text(node, src) end
M.text = text

-- Names a node refers to: every identifier except table keys and the
-- right-hand side of `a.b` / `a:b`.
local function references(node, src, out)
  out = out or {}
  if node:type() == "identifier" then
    local parent = node:parent()
    local skip = false
    if parent then
      local key = ({ dot_index_expression = "field", method_index_expression = "method", field = "name" })[parent:type()]
      skip = key ~= nil and parent:field(key)[1] == node
    end
    if not skip then out[text(node, src)] = true end
  end
  for child in node:iter_children() do
    if child:named() then references(child, src, out) end
  end
  return out
end

-- The file's top-level `local` statements, in order: `{ node, names, value }`.
function M.top_locals(root, src)
  local out = {}
  for child, field in root:iter_children() do
    if field == "local_declaration" then
      local names, value = {}, nil
      if child:type() == "function_declaration" then
        local name = child:field("name")[1]
        if name then names[1] = text(name, src) end
        value = child
      else
        local assignment = child:named_child(0)
        local list = assignment
        if assignment and assignment:type() == "assignment_statement" then
          list = assignment:named_child(0)
          value = assignment:named_child(1)
        end
        if list and list:type() == "variable_list" then
          for id in list:iter_children() do
            if id:type() == "identifier" then names[#names + 1] = text(id, src) end
          end
        end
      end
      if #names > 0 then out[#out + 1] = { node = child, names = names, value = value } end
    end
  end
  return out
end

--- Every snippet call in the file: a call that is an entry of a table and
--- not inside another such call.
function M.snippet_calls(root)
  local out = {}
  local function walk(node, inside)
    for child in node:iter_children() do
      local is_call = child:type() == "function_call" and node:type() == "field"
      if is_call and not inside then out[#out + 1] = child end
      walk(child, inside or is_call)
    end
  end
  walk(root, false)
  return out
end

local function literal(node, src)
  if not (node and node:type() == "string") then return nil end
  local fn = loadstring("return " .. text(node, src))
  if not fn then return nil end
  setfenv(fn, {})
  local ok, value = pcall(fn)
  return ok and type(value) == "string" and value or nil
end

-- What a call states outright: its trigger(s) and name, as literals.
local function stated(call, src)
  local out = { triggers = {} }
  local args = call:field("arguments")[1]
  if not args then return out end
  -- A copy wraps the call: replaces(link, s(...)) states what s(...) states.
  local callee = call:field("name")[1]
  if callee and text(callee, src):match("replaces$") then
    local inner = args:named_child(1)
    if inner and inner:type() == "function_call" then return stated(inner, src) end
  end
  local first = args:named_child(0)
  if first and first:type() == "table_constructor" then
    for field in first:iter_children() do
      local key = field:type() == "field" and field:field("name")[1]
      key = key and text(key, src)
      if key == "trig" then out.triggers[#out.triggers + 1] = literal(field:field("value")[1], src) end
      if key == "name" then out.name = literal(field:field("value")[1], src) end
    end
  elseif first and first:type() == "string" then
    out.triggers[1] = literal(first, src)
  end
  if #out.triggers == 0 and not out.name then
    for arg in args:iter_children() do out.triggers[#out.triggers + 1] = literal(arg, src) end
  end
  return out
end

local function states(call, src, trigger, name)
  local said = stated(call, src)
  if trigger and vim.tbl_contains(said.triggers, trigger) then return true end
  return said.name ~= nil and name ~= nil and name ~= trigger and said.name == name
end

--- The call that builds a snippet: `{ trigger, name, line, nth, count }`
--- (line 1-based as LuaSnip records it; nth among the file's snippets with
--- that trigger, count how many). Several calls stating it: its place
--- decides; none: the only call on the recorded line.
---@return snipdex.Node?
function M.find_call(root, src, want)
  local calls = M.snippet_calls(root)
  local stating = vim.tbl_filter(function(c) return states(c, src, want.trigger, want.name) end, calls)
  if #stating == 1 then return stating[1] end
  local row = want.line and (want.line - 1) or nil
  if #stating > 1 then
    if row then
      local covering = vim.tbl_filter(function(c)
        local sr, _, er = c:range()
        return sr <= row and row <= er
      end, stating)
      if #covering == 1 then return covering[1] end
    end
    if want.nth and want.count == #stating then return stating[want.nth] end
    return nil
  end
  if not row then return nil end
  local covering = vim.tbl_filter(function(c)
    local sr, _, er = c:range()
    return sr <= row and row <= er
  end, calls)
  return #covering == 1 and covering[1] or nil
end

--- The top-level locals `call` needs, in file order.
function M.dependencies(locals, call, src)
  local needed = {}
  local function declaration(name, row)
    local best
    for idx, decl in ipairs(locals) do
      if decl.node:start() < row and vim.tbl_contains(decl.names, name) then best = idx end
    end
    return best
  end
  local queue = { { refs = references(call, src), row = call:start() } }
  while #queue > 0 do
    local item = table.remove(queue)
    for name in pairs(item.refs) do
      local idx = declaration(name, item.row)
      if idx and not needed[idx] then
        needed[idx] = true
        local decl = locals[idx]
        if decl.value then table.insert(queue, { refs = references(decl.value, src), row = decl.node:start() }) end
      end
    end
  end
  local out = {}
  for idx, decl in ipairs(locals) do
    if needed[idx] then out[#out + 1] = decl end
  end
  return out
end

-- Rows of `node` (relative to its first) inside a multi-line string.
local function string_rows(node)
  local base = node:start()
  local out = {}
  local function walk(n)
    if n:type() == "string" then
      local sr, _, er = n:range()
      for r = sr + 1, er do out[r - base] = true end
      return
    end
    for child in n:iter_children() do walk(child) end
  end
  walk(node)
  return out
end

-- The call as lines, marked `snippetType = "autosnippet"` when asked.
local function call_lines(call, src, auto)
  local lines = vim.split(text(call, src), "\n", { plain = true })
  if not auto then return lines end
  local callee = call:field("name")[1]
  local name = callee and text(callee, src)
  local args = call:field("arguments")[1]
  local ctx = args and args:named_child(0)
  if not (ctx and vim.tbl_contains({ "s", "snippet", "ls.s", "ls.snippet" }, name)) then return lines, false end
  local r0, c0 = call:start()
  local r, c, _, ec = ctx:range()
  local i = r - r0 + 1
  local col = (r == r0) and (c - c0) or c
  local line = lines[i]
  if ctx:type() == "table_constructor" then
    if text(ctx, src):find("snippetType", 1, true) then return lines end
    local gap = line:sub(col + 2, col + 2):match("%s") and "" or " "
    lines[i] = line:sub(1, col + 1) .. ' snippetType = "autosnippet",' .. gap .. line:sub(col + 2)
  elseif ctx:type() == "string" and select(3, ctx:range()) == r then
    local ecol = (r == r0) and (ec - c0) or ec
    lines[i] = line:sub(1, col) .. ('{ trig = %s, snippetType = "autosnippet" }'):format(line:sub(col + 1, ecol))
      .. line:sub(ecol + 1)
  else
    return lines, false
  end
  return lines
end

local function indent_unit(lines, fallback)
  for _, line in ipairs(lines) do
    local ws = line:match("^(%s+)%S")
    if ws then return ws:sub(1, 1) == "\t" and "\t" or ws end
  end
  return fallback
end

local function convert(ws, from, to)
  if ws == "" or from == to then return ws end
  local tabs = select(2, ws:gsub("\t", ""))
  local spaces = #ws - tabs
  local width = from == "\t" and vim.o.tabstop or #from
  return string.rep(to, tabs + math.floor(spaces / width)) .. string.rep(" ", spaces % width)
end

-- Where the copy goes: the n-th table the file returns, directly or through
-- a top-level local, and the statement it belongs to.
local function target_table(root, src, n)
  for child in root:iter_children() do
    if child:type() == "return_statement" then
      local list = child:named_child(0)
      local first = list and list:named_child(n - 1)
      if first and first:type() == "table_constructor" then return first, child end
      if first and first:type() == "identifier" then
        local name = text(first, src)
        for _, decl in ipairs(M.top_locals(root, src)) do
          if vim.tbl_contains(decl.names, name) and decl.value and decl.value:named_child(0)
            and decl.value:named_child(0):type() == "table_constructor" then
            return decl.value:named_child(0), decl.node
          end
        end
      end
      return nil
    end
  end
end

-- A Lua string literal for any string.
local function lua_string(s)
  return '"' .. s:gsub('[%c"\\]', function(c)
    if c == '"' then return '\\"' end
    if c == "\\" then return "\\\\" end
    if c == "\n" then return "\\n" end
    if c == "\t" then return "\\t" end
    return ("\\%03d"):format(c:byte())
  end) .. '"'
end
M.lua_string = lua_string

local IDENT = "^[%a_][%w_]*$"
local function lua_key(k)
  if k:match(IDENT) and not require("snipdex.hash").KEYWORDS[k] then return k end
  return "[" .. lua_string(k) .. "]"
end

--- A small Lua table literal from ordered fields `{ {k, v}, ... }`; values
--- are strings, integers, booleans or nested lists of such pairs.
function M.lua_table(fields)
  local parts = {}
  for _, kv in ipairs(fields) do
    local k, v = kv[1], kv[2]
    local val
    if type(v) == "string" then val = lua_string(v)
    elseif type(v) == "number" then val = ("%d"):format(v)
    elseif type(v) == "boolean" then val = tostring(v)
    else val = M.lua_table(v) end
    parts[#parts + 1] = (k and (lua_key(k) .. " = ") or "") .. val
  end
  return "{ " .. table.concat(parts, ", ") .. " }"
end

--- A body as a Lua long string (§12.1): `\r` removed as LuaSnip's parser
--- removes it, the level chosen over `body .. "]"`, one leading newline the
--- long string drops.
function M.long_string(body)
  body = body:gsub("\r", "")
  local s, level = body .. "]", 0
  while s:find("]" .. ("="):rep(level) .. "]", 1, true) do level = level + 1 end
  local eq = ("="):rep(level)
  return "[" .. eq .. "[\n" .. body .. "]" .. eq .. "]"
end

--- A JSON entry's copy expression (§12.1): `parse(ctx, body, opts)` for one
--- prefix, `ms({...}, parse(nil, body, opts))` for several.
---@param key string the entry's JSON key
---@param entry table
---@param name string? the name to give the copy (a suffixed one on a clash)
---@return string
function M.json_expression(key, entry, name)
  local body = entry.body
  if type(body) == "table" then body = table.concat(vim.tbl_map(tostring, body), "\n") end
  body = tostring(body or "")
  local desc = entry.description
  if type(desc) == "table" then desc = table.concat(desc, "\n") end
  if type(desc) ~= "string" or desc == "" then desc = key end
  local ctx = { { "name", name or key }, { "dscr", desc } }
  local ls_ = type(entry.luasnip) == "table" and entry.luasnip or {}
  if type(ls_.priority) == "number" then ctx[#ctx + 1] = { "priority", ls_.priority } end
  if type(ls_.wordTrig) == "boolean" then ctx[#ctx + 1] = { "wordTrig", ls_.wordTrig } end
  if ls_.autotrigger == true then ctx[#ctx + 1] = { "snippetType", "autosnippet" } end
  local prefixes = type(entry.prefix) == "table" and entry.prefix or { entry.prefix }
  local opts = "{ trim_empty = false, dedent = false }"
  if #prefixes == 1 then
    table.insert(ctx, 1, { "trig", tostring(prefixes[1]) })
    return ("parse(%s, %s, %s)"):format(M.lua_table(ctx), M.long_string(body), opts)
  end
  local list = {}
  for _, p in ipairs(prefixes) do list[#list + 1] = { nil, { { "trig", tostring(p) } } } end
  list[#list + 1] = { "common", ctx }
  return ("ms(%s, parse(nil, %s, %s))"):format(M.lua_table(list), M.long_string(body), opts)
end

--- The header a copy file needs (§12.1), minus what it already declares.
---@param have table<string, true> names the file declares
---@param json boolean
---@return string[] lines, string[] names
function M.header(have, json)
  local lines, names = {}, {}
  if not have.replaces then
    lines[#lines + 1] = 'local ok_sd, sd = pcall(require, "snipdex")'
    lines[#lines + 1] = "local replaces = ok_sd and sd.replaces or function(_, snip) return snip end"
    names[#names + 1] = "replaces"
  end
  if json and not have.parse then
    lines[#lines + 1] = 'local parse = require("luasnip").parser.parse_snippet'
    names[#names + 1] = "parse"
  end
  if json and not have.ms then
    lines[#lines + 1] = 'local ms = require("luasnip").multi_snippet'
    names[#names + 1] = "ms"
  end
  return lines, names
end

--- A new copy file's text.
function M.new_file() return { "return {", "}" } end

--- Insert a copy into a buffer: `copy = { link = string, body = string[]
--- (the expression's lines, first unindented), deps = string[] (top-level
--- lines, with `names`), dep_names = string[][], json = bool, auto = bool }`.
--- Returns the row (1-based) of the `replaces(` line, or nil and why.
---@param buf integer
---@param copy table
---@return integer?, string?
function M.insert(buf, copy)
  local src = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  local root = M.parse(src)
  local tbl, stmt
  if copy.auto then tbl, stmt = target_table(root, src, 2) end
  local into_autos = tbl ~= nil
  if not tbl then tbl, stmt = target_table(root, src, 1) end
  if not tbl then return nil, "the file does not end in `return { ... }`" end
  local body = copy.body
  if copy.auto and not into_autos and copy.mark_auto then body = copy.mark_auto() end

  local all = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local unit = indent_unit(all, vim.bo[buf].expandtab and string.rep(" ", vim.fn.shiftwidth()) or "\t")
  if unit == "" then unit = "  " end
  local fields = {}
  for child in tbl:iter_children() do
    if child:type() == "field" then fields[#fields + 1] = child end
  end
  local last = fields[#fields]
  local indent = last and all[last:start() + 1]:match("^%s*") or (all[select(3, tbl:range()) + 1]:match("^%s*") .. unit)

  local block = { indent .. "replaces(", indent .. unit .. copy.link .. "," }
  for i, line in ipairs(body) do
    if i == 1 then
      block[#block + 1] = indent .. unit .. line
    elseif copy.keep and copy.keep[i - 1] then
      block[#block + 1] = line
    else
      local rest = line
      if copy.base and vim.startswith(line, copy.base) then rest = line:sub(#copy.base + 1) else rest = line:gsub("^%s*", "") end
      local lead, b = rest:match("^(%s*)(.*)$")
      block[#block + 1] = b == "" and "" or (indent .. unit .. convert(lead, copy.src_unit or unit, unit) .. b)
    end
  end
  block[#block] = block[#block] .. ""
  block[#block + 1] = indent .. "),"

  local row, col
  if last then
    local er, ec = select(3, last:range())
    local after = all[er + 1]:sub(ec + 1)
    local sep = after:match("^%s*[,;]")
    row, col = er, ec + (sep and #sep or 0)
    if not sep then
      vim.api.nvim_buf_set_text(buf, row, col, row, col, { "," })
      col = col + 1
    end
  else
    row, col = tbl:start()
    col = col + 1
  end
  vim.api.nvim_buf_set_text(buf, row, col, row, col, vim.list_extend({ "" }, block))
  local copy_row = row + 2

  -- The header and helpers it needs, above the statement holding the table.
  local have = {}
  for _, decl in ipairs(M.top_locals(root, src)) do
    if stmt and decl.node:start() < stmt:start() then
      for _, n in ipairs(decl.names) do have[n] = true end
    end
  end
  local lines = M.header(have, copy.json)
  for i, dep in ipairs(copy.deps or {}) do
    local names = copy.dep_names[i]
    local fresh = vim.tbl_filter(function(n) return not have[n] end, names)
    if #fresh == #names then
      vim.list_extend(lines, dep)
      for _, n in ipairs(names) do have[n] = true end
    end
  end
  if #lines > 0 and stmt then
    lines[#lines + 1] = ""
    vim.api.nvim_buf_set_lines(buf, stmt:start(), stmt:start(), false, lines)
    copy_row = copy_row + #lines
  end
  return copy_row
end

--- A Lua original's copy material: its call's lines and the helpers it
--- needs, from the file text. nil when its call cannot be found.
---@param src string the original file's text
---@param want table see find_call
---@return table?
function M.lua_material(src, want)
  local root = M.parse(src)
  local call = M.find_call(root, src, want)
  if not call then return nil end
  local deps, names = {}, {}
  for _, decl in ipairs(M.dependencies(M.top_locals(root, src), call, src)) do
    deps[#deps + 1] = vim.split(text(decl.node, src), "\n", { plain = true })
    names[#names + 1] = decl.names
  end
  local lines = call_lines(call, src, false)
  return {
    call_text = text(call, src),
    line = call:start() + 1,
    body = lines,
    mark_auto = function() return call_lines(call, src, true) end,
    keep = string_rows(call),
    base = vim.split(src, "\n", { plain = true })[call:start() + 1]:match("^%s*"),
    src_unit = indent_unit(vim.split(src, "\n", { plain = true }), "  "),
    deps = deps,
    dep_names = names,
  }
end

--- Every `replaces(link, expr)` call in a file, with its link evaluated as
--- a literal table (nil when it is not one): `{ call, link_node, expr, link }`.
function M.replaces_calls(root, src)
  local out = {}
  local function walk(node)
    for child in node:iter_children() do
      if child:type() == "function_call" then
        local callee = child:field("name")[1]
        if callee and text(callee, src):match("replaces$") then
          local args = child:field("arguments")[1]
          local ln, ex = args and args:named_child(0), args and args:named_child(1)
          local value
          if ln and ln:type() == "table_constructor" then
            local fn = loadstring("return " .. text(ln, src))
            if fn then
              setfenv(fn, {})
              local ok, v = pcall(fn)
              value = ok and type(v) == "table" and v or nil
            end
          end
          out[#out + 1] = { call = child, link_node = ln, expr = ex, link = value }
        end
      end
      walk(child)
    end
  end
  walk(root)
  return out
end

--- The `replaces(link, expr)` call covering a row of a copy file: the call
--- node, its link table node and its expression node.
---@return snipdex.Node?, snipdex.Node?, snipdex.Node?
function M.replaces_at(root, src, row)
  local found
  local function walk(node)
    for child in node:iter_children() do
      if child:type() == "function_call" then
        local callee = child:field("name")[1]
        local sr, _, er = child:range()
        if callee and text(callee, src):match("replaces$") and sr <= row and row <= er then
          found = child
        end
      end
      walk(child)
    end
  end
  walk(root)
  if not found then return nil end
  local args = found:field("arguments")[1]
  return found, args and args:named_child(0), args and args:named_child(1)
end

return M
