--- Copies (design §12): the `replaces` link, what an on copy replaces
--- (§12.2), staleness (§12.3) and the copy actions.
local intake = require("snipdex.intake")
local identity = require("snipdex.identity")
local catalog = require("snipdex.catalog")
local policy = require("snipdex.policy")
local paths = require("snipdex.paths")
local port = require("snipdex.port")
local store = require("snipdex.store")
local hash = require("snipdex.hash")
local extract = require("snipdex.extract")
local jsonc = require("snipdex.jsonc")

local M = {}

local links = setmetatable({}, { __mode = "k" }) -- object -> parsed link
local invalid_links = {}                         -- where an invalid link was written, for health
local user_root                                   -- your config root, or false

local LINK_FIELDS = { collection = true, file = true, name = true, trigger = true, nth = true, hint = true, hash = true }

--- Parse a link (§12.1). Format version 1: `{ collection, file, <key
--- fields>, hint?, hash?, _…? }`; a field it does not know whose name does
--- not start with `_` makes it replace nothing (F-LINK). The old shape
--- `{ owner, file, trigger?, nth?, line?, ft? }` resolves by the old rules.
---@return table? parsed, string? why
function M.parse_link(link)
  if type(link) ~= "table" then return nil, "the link is not a table" end
  if link.owner ~= nil then
    if type(link.owner) ~= "string" or type(link.file) ~= "string" then
      return nil, "an old-shape link needs owner and file"
    end
    -- The old shape has exactly these fields; anything else (a format-1
    -- field, or one added later) could only narrow it, so it is invalid,
    -- never ignored (F-LINK).
    local OLD = { owner = true, file = true, trigger = true, nth = true, line = true, ft = true }
    for k in pairs(link) do
      if type(k) ~= "string" or (not OLD[k] and k:sub(1, 1) ~= "_") then
        return nil, "unknown field " .. tostring(k) .. " in an old-shape link"
      end
    end
    return { kind = "old", owner = link.owner, file = link.file, trigger = link.trigger,
      nth = tonumber(link.nth), line = tonumber(link.line), ft = link.ft }
  end
  local rec = { state = "on" }
  for k, v in pairs(link) do
    if type(k) ~= "string" then return nil, "a field without a name" end
    if LINK_FIELDS[k] then
      if k ~= "hash" then rec[k] = v end
    elseif k:sub(1, 1) ~= "_" then
      return nil, "unknown field " .. k
    end
  end
  local v, why = policy.validate(rec)
  if not v then return nil, why end
  if v.level ~= 4 then return nil, "a link names one snippet" end
  if link.hash ~= nil and type(link.hash) ~= "string" then return nil, "bad hash" end
  v.state, v.level = nil, nil
  return { kind = "v1", rec = v, hash = link.hash }
end

--- `replaces(link, snip_or_ms)`: what copies call (§12.1). Records the link
--- on the object and returns it unchanged; never raises.
function M.replaces(link, snip)
  if type(snip) ~= "table" then return snip end
  local parsed, why = M.parse_link(link)
  if parsed then
    links[snip] = parsed
  else
    local where = debug.getinfo(2, "Sl")
    local at = where and where.source and (where.source:gsub("^@", "") .. ":" .. (where.currentline or 0)) or "?"
    invalid_links[at] = why
    links[snip] = { invalid = why, at = at }
  end
  return snip
end

function M.link_of(obj) return links[obj] end

function M.configure(opts) user_root = opts.user_root end

-- Old-shape links ----------------------------------------------------------

local function old_target(link)
  local dir
  if link.owner == "config" then
    dir = vim.fn.stdpath("config")
  else
    for _, p in ipairs(port.list()) do
      if p.name == link.owner then dir = p.dir end
    end
  end
  if not dir then return nil end
  return (paths.comparable(vim.fs.normalize(dir .. "/" .. link.file)))
end

-- The instances an old-shape link resolves to among `cands` (§17 step 2):
-- no trigger means the whole file; a trigger matching several means all of
-- them unless nth or line picks one; ft is honoured.
local function old_matches(link, cands)
  local target = old_target(link)
  if not target then return {} end
  local same = {}
  for _, o in ipairs(cands) do
    local info = intake.info(o)
    if info and info.cpath == target and (not link.ft or vim.tbl_contains(info.ftlist, link.ft))
      and (link.trigger == nil or rawget(intake.base_of(o), "trigger") == link.trigger) then
      same[#same + 1] = o
    end
  end
  if link.trigger and (link.nth or link.line) and #same > 1 then
    table.sort(same, function(a, b) return (intake.info(a).line or 0) < (intake.info(b).line or 0) end)
    if link.nth then return { same[link.nth] } end
    for _, o in ipairs(same) do
      if intake.info(o).line == link.line then return { o } end
    end
    return {}
  end
  return same
end

--- Mark the originals an on copy replaces in a context (§9.2 step 0,
--- §12.2): wherever the copy applies, which it does to be in `applying`.
---@param res table instance -> result
---@param applying table[] instances applying in the context
function M.mark(res, applying)
  local copies, by_col = {}, {}
  for _, inst in ipairs(applying) do
    local info = intake.info(inst)
    local r = res[inst]
    if info then
      if info.link and info.link.kind and r.state == "on" then copies[#copies + 1] = inst end
      local l = by_col[info.collection]
      if not l then l = {}; by_col[info.collection] = l end
      l[#l + 1] = inst
    end
  end
  for _, c in ipairs(copies) do
    local link = intake.info(c).link
    if link.kind == "v1" then
      for _, o in ipairs(by_col[link.rec.collection] or {}) do
        if o ~= c and identity.selects(link.rec, o, res[o].ft) then res[o].replaced = c end
      end
    else
      for _, o in ipairs(old_matches(link, applying)) do
        if o ~= c then res[o].replaced = c end
      end
    end
  end
end

-- Originals as text -------------------------------------------------------

local function read(path)
  local fd = io.open(path, "rb")
  if not fd then return nil end
  local t = fd:read("*a")
  fd:close()
  return t
end

local function abs_path(collection, file, fmt)
  local c = catalog.get(collection)
  local root = c and c.roots[fmt or "lua"]
  if not root then
    for _, r in pairs(c and c.roots or {}) do root = r end
  end
  return root and (root .. "/" .. file) or nil
end

-- The entry a record resolves to, with its format and absolute path.
local function original_of(rec)
  local r = identity.resolve(rec)
  if r.status ~= "resolved" then return nil, r end
  local e = r.entries[1]
  local inst = e.instances[1]
  local info = intake.info(inst) or {}
  local trigger = rawget(intake.base_of(inst), "trigger")
  -- Its place among the file's snippets with that trigger, for find_call.
  local nth, count = 1, 1
  local cset = identity._sets_of(inst)[1]
  if cset and trigger and cset.by_trig[trigger] then
    count = #cset.by_trig[trigger]
    local mine = identity.entry(inst)
    nth = mine and mine.nth or 1
  end
  return { entry = e, inst = inst, fmt = info.fmt, path = abs_path(rec.collection, rec.file, info.fmt),
    trigger = trigger, name = rawget(intake.base_of(inst), "name"), line = e.line, nth = nth, count = count }, r
end

--- The current original's text, for a diff (§14 `C.original`): a Lua
--- original's call, or what a fresh copy of a JSON original would hold.
---@param rec table an identity
---@return { text: string[]?, file: string?, line: integer?, format: string?, hash: string?, entry: table?, material: table?, refused: string? }
function M.original(rec)
  local o, r = original_of(rec)
  if not o then return { refused = r and r.status or "not found" } end
  local src = o.path and read(o.path)
  if not src then return { refused = "missing file" } end
  if o.fmt == "lua" then
    local m = extract.lua_material(src, o)
    if not m then return { refused = "no literal call" } end
    return { text = vim.split(m.call_text, "\n", { plain = true }), file = o.path, line = m.line, format = "lua",
      hash = hash.lua(m.call_text), material = m }
  end
  local data = jsonc.decode(src)
  local entry = type(data) == "table" and data[rec.name] or nil
  if type(entry) ~= "table" then return { refused = "no such entry" } end
  local expr = extract.json_expression(rec.name, entry)
  local lines = jsonc.key_lines(src)[rec.name]
  return { text = vim.split(expr, "\n", { plain = true }), file = o.path, line = lines and lines[1], format = "vscode",
    hash = hash.json(entry), entry = entry }
end

-- Staleness ---------------------------------------------------------------

-- Whether a literal link table says what a parsed link says.
local function same_link(value, link)
  local p = M.parse_link(value)
  if not p or p.kind ~= link.kind then return false end
  if p.kind == "old" then
    return p.owner == link.owner and p.file == link.file and p.trigger == link.trigger and p.nth == link.nth
      and p.line == link.line and p.ft == link.ft
  end
  return policy.same_selector(p.rec, link.rec)
end

-- A copy's replaces call in `src`: by its recorded line when it has one,
-- else (an ms(), which records none) by its link's text.
local function locate_copy(inst, src)
  local info = intake.info(inst) or {}
  local root = extract.parse(src)
  local calls = extract.replaces_calls(root, src)
  local line = info and info.line
  local hits = {}
  for _, c in ipairs(calls) do
    if c.link and same_link(c.link, info.link) then hits[#hits + 1] = c end
  end
  if line then
    for _, c in ipairs(hits) do
      local sr, _, er = c.call:range()
      if sr <= line - 1 and line - 1 <= er then return c end
    end
  end
  return hits[1]
end

-- The file a copy instance was loaded from.
local function copy_file(inst)
  local src_info = rawget(inst, "_source") or rawget(intake.base_of(inst), "_source")
  if src_info and src_info.file then return src_info.file end
  local info = intake.info(inst)
  return info and info.cpath
end

-- The copy's own expression (the second argument of its replaces call).
local function copy_expression(inst)
  local file = copy_file(inst)
  local src = file and read(file)
  if not src then return nil end
  local c = locate_copy(inst, src)
  if not (c and c.expr) then return nil end
  return extract.text(c.expr, src), file, c.expr:start() + 1
end

--- A copy's state (§12.3): "ok", "expired", "orphaned", "identical",
--- "untracked", "pending" or "invalid".
---@param inst table a copy instance
---@return table
function M.status(inst)
  local info = intake.info(inst)
  local link = info and info.link
  if not link then return { status = "none" } end
  if link.invalid then return { status = "invalid", why = link.invalid } end
  if link.kind == "old" then
    if not old_target(link) then return { status = "pending" } end
    local all = {}
    intake.each(function(i) all[#all + 1] = i end)
    if #old_matches(link, all) > 0 then return { status = "untracked" } end
    local path = old_target(link)
    if path and not vim.uv.fs_stat(path) then return { status = "orphaned" } end
    return { status = "untracked" }
  end
  local o, r = original_of(link.rec)
  if not o then
    local st = r and r.status
    if st == "orphaned" or st == "ambiguous" then return { status = "orphaned", why = r.why or st } end
    return { status = "pending", why = r and r.why }
  end
  if not link.hash or not hash.scheme(link.hash) then return { status = "untracked", original = o } end
  local cur = M.original(link.rec)
  if not cur.hash then return { status = "pending", why = cur.refused } end
  if cur.hash ~= link.hash then return { status = "expired", original = o, current = cur.hash } end
  local mine = copy_expression(inst)
  if mine then
    local expected = cur.format == "lua" and table.concat(cur.text, "\n")
      or extract.json_expression(link.rec.name, cur.entry, rawget(intake.base_of(inst), "name"))
    if hash.lua_text(mine) == hash.lua_text(expected) then return { status = "identical", original = o } end
  end
  return { status = "ok", original = o }
end

--- Every live copy instance, one per entry.
local function copy_instances()
  local out, seen = {}, {}
  intake.each(function(inst, info)
    if info and info.link then
      local key = identity.key(inst) or inst
      if not seen[key] then
        seen[key] = true
        out[#out + 1] = inst
      end
    end
  end)
  return out
end

--- Check every copy and announce what changed (§12.3): one notice per
--- session for expired copies, one per orphaned copy.
function M.check()
  local expired, counts = {}, { expired = 0, orphaned = 0, identical = 0, untracked = 0, invalid = 0 }
  for _, inst in ipairs(copy_instances()) do
    local st = M.status(inst)
    if counts[st.status] then counts[st.status] = counts[st.status] + 1 end
    local id = identity.of(inst)
    if st.status == "expired" then expired[#expired + 1] = id end
    if st.status == "orphaned" then
      store.notice("orphaned", vim.inspect(id, { newline = "", indent = "" }), { copy = id })
    end
  end
  if #expired > 0 then store.notice("expired", "copies", { items = expired, count = #expired }) end
  return counts
end

local scheduled = false
--- Check on the next tick, once however many loads ask.
function M.schedule_check()
  if scheduled then return end
  scheduled = true
  vim.schedule(function()
    scheduled = false
    pcall(M.check)
    pcall(function() require("snipdex.views").notice_orphans() end)
  end)
end

function M.invalid_links() return vim.deepcopy(invalid_links) end

-- Actions -------------------------------------------------------------------

-- A copy instance by its own identity.
local function copy_by_identity(id)
  local r = identity.resolve(id)
  if r.status ~= "resolved" then return nil end
  for _, e in ipairs(r.entries) do
    for _, inst in ipairs(e.instances) do
      if intake.info(inst) and intake.info(inst).link then return inst end
    end
  end
end

local function open(path)
  local buf = vim.fn.bufadd(path)
  vim.fn.bufload(buf)
  vim.bo[buf].buflisted = true
  return buf
end

local function slug(collection)
  return (collection:match("^[^/]+") or collection):lower()
end

local function link_text(rec, h)
  local fields = { { "collection", rec.collection }, { "file", rec.file } }
  if rec.name then fields[#fields + 1] = { "name", rec.name } end
  if rec.trigger then
    fields[#fields + 1] = { "trigger", rec.trigger }
    fields[#fields + 1] = { "nth", rec.nth }
  end
  if rec.hint then fields[#fields + 1] = { "hint", { { "trigger", rec.hint.trigger }, { "nth", rec.hint.nth } } } end
  if h then fields[#fields + 1] = { "hash", h } end
  return extract.lua_table(fields)
end

--- Copy an original into `<root>/<ft>/<slug>.lua`, in the buffer, unsaved
--- (§12.1). `ft` is the filetype of the row acted on.
---@param id table the original's identity
---@param ft string
---@return table `{ path, line, buf }` or `{ refused = cause }`
function M.copy(id, ft)
  if not user_root then return { refused = "no_user" } end
  if id.unnamed then return { refused = "unnamed", cause = id.unnamed } end
  if not id.file then return { refused = "runtime" } end
  local col = catalog.get(id.collection)
  if col and col.tier == "user" then
    local o = original_of(id)
    return { refused = "yours", path = o and o.path, line = o and o.line }
  end
  -- An existing copy of it for this filetype opens instead.
  for _, inst in ipairs(copy_instances()) do
    local info = intake.info(inst) or {}
    local link = info.link or {}
    if link.kind == "v1" and policy.same_selector(link.rec, id) and vim.tbl_contains(info.ftlist, ft) then
      local src = rawget(inst, "_source") or rawget(intake.base_of(inst), "_source") or {}
      return { path = src.file, line = src.line, existing = true }
    end
  end
  local cur = M.original(id)
  if cur.refused then return { refused = cur.refused == "no literal call" and "no_literal_call" or cur.refused } end

  local path = vim.fs.normalize(user_root) .. "/" .. ft .. "/" .. slug(id.collection) .. ".lua"
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local buf = open(path)
  if vim.api.nvim_buf_line_count(buf) <= 1 and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == "" then
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, extract.new_file())
  end
  local rec = { collection = id.collection, file = id.file, name = id.name, trigger = id.trigger, nth = id.nth,
    hint = id.hint }
  local link = link_text(rec, cur.hash)
  -- Already inserted but not saved: found, not duplicated.
  local needle = link_text(rec, nil):sub(1, -3) -- without the closing brace
  for i, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
    local at = line:find(needle, 1, true)
    -- The needle must end where a field ends: `nth = 1` is not `nth = 12`.
    local after = at and line:sub(at + #needle, at + #needle + 1)
    if after and (after == " }" or after:sub(1, 1) == ",") then
      return { path = path, line = i, buf = buf, pending = true }
    end
  end

  local o = original_of(id)
  local oinfo = o and intake.info(o.inst)
  local auto = oinfo ~= nil and oinfo.kind == "autosnippets"
  local copy
  if cur.format == "lua" then
    local m = cur.material or {}
    copy = { link = link, body = m.body, keep = m.keep, base = m.base, src_unit = m.src_unit, deps = m.deps,
      dep_names = m.dep_names, auto = auto, mark_auto = m.mark_auto }
  else
    -- A name already in the target file gets a suffix (§12.1).
    local name, n = id.name, 1
    local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
    while text:find("name = " .. extract.lua_string(name), 1, true) do
      n = n + 1
      name = ("%s (%d)"):format(id.name, n)
    end
    local expr = extract.json_expression(id.name, cur.entry, name)
    copy = { link = link, body = vim.split(expr, "\n", { plain = true }), json = true, keep = {}, base = "",
      auto = false }
    -- A long string's continuation lines are text, not code.
    for i = 2, #copy.body do copy.keep[i - 1] = true end
  end
  local row, why = extract.insert(buf, copy)
  if not row then return { refused = "no_table", cause = why, path = path } end
  return { path = path, line = row, buf = buf }
end

-- The replaces call of a copy, in its file's buffer.
local function copy_in_buffer(id)
  local inst = copy_by_identity(id)
  if not inst then return nil, "no such copy" end
  local file = copy_file(inst)
  if not file then return nil, "no source" end
  local buf = open(file)
  local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  local c = locate_copy(inst, text)
  if not c then return nil, "the copy's replaces call was not found" end
  return { inst = inst, buf = buf, text = text, call = c.call, link = c.link_node, expr = c.expr, path = file }
end

--- A copy's two sides for a diff (§12.3 `<A-d>`): the copy's expression and
--- what a fresh copy of the current original would hold.
---@param id table the copy's identity
---@return { mine: string[], theirs: string[], file: string?, line: integer? }|{ refused: string }
function M.diff(id)
  local inst = copy_by_identity(id)
  if not inst then return { refused = "no such copy" } end
  local link = intake.info(inst).link
  if not link or link.kind ~= "v1" then return { refused = "untracked" } end
  local mine = copy_expression(inst)
  local cur = M.original(link.rec)
  if not mine or cur.refused then return { refused = cur.refused or "copy not found" } end
  local theirs = cur.format == "lua" and cur.text
    or vim.split(extract.json_expression(link.rec.name, cur.entry, rawget(intake.base_of(inst), "name")), "\n", { plain = true })
  return { mine = vim.split(mine, "\n", { plain = true }), theirs = theirs, file = cur.file, line = cur.line }
end

--- Restore the original (§12.3): delete the copy's block in the buffer,
--- unsaved; saving brings the original back.
function M.restore(id)
  local c, why = copy_in_buffer(id)
  if not c then return { refused = why } end
  local sr, _, er, ec = c.call:range()
  local lines = vim.api.nvim_buf_get_lines(c.buf, sr, er + 1, false)
  local tail = lines[#lines]:sub(ec + 1):gsub("^%s*[,;]", "")
  local head = lines[1]:sub(1, select(2, c.call:start()))
  if head:match("^%s*$") and tail:match("^%s*$") then
    vim.api.nvim_buf_set_lines(c.buf, sr, er + 1, false, {})
  else
    vim.api.nvim_buf_set_lines(c.buf, sr, er + 1, false, { head .. tail })
  end
  return { path = c.path, line = sr + 1, buf = c.buf }
end

--- Acknowledge a copy (§12.3): record the original's current hash in the
--- link, in the buffer, unsaved. On an orphaned copy: unlink, leaving a
--- plain snippet of yours.
function M.acknowledge(id)
  local c, why = copy_in_buffer(id)
  if not c then return { refused = why } end
  local st = M.status(c.inst)
  if st.status == "orphaned" then
    local sr, sc, er, ec = c.call:range()
    local inner = vim.split(extract.text(c.expr, c.text), "\n", { plain = true })
    vim.api.nvim_buf_set_text(c.buf, sr, sc, er, ec, inner)
    return { path = c.path, line = sr + 1, buf = c.buf, unlinked = true }
  end
  local link = intake.info(c.inst).link
  local rec = link.kind == "v1" and link.rec or nil
  if not rec then
    -- An old-shape link (§12.3 untracked): it becomes a format-1 link to
    -- the one original it resolves to, with that original's hash.
    local all = {}
    intake.each(function(i) all[#all + 1] = i end)
    local hits = old_matches(link, all)
    local named
    for _, h in ipairs(hits) do
      local hid = identity.of(h)
      if hid and not hid.unnamed then
        if named and not vim.deep_equal(named, hid) then return { refused = "ambiguous" } end
        named = hid
      end
    end
    if not named then return { refused = "old_shape_unresolved" } end
    rec = named
  end
  local cur = M.original(rec)
  if not cur.hash then return { refused = cur.refused } end
  local sr, sc, er, ec = c.link:range()
  local new = vim.split(link_text(rec, cur.hash), "\n", { plain = true })
  vim.api.nvim_buf_set_text(c.buf, sr, sc, er, ec, new)
  return { path = c.path, line = sr + 1, buf = c.buf }
end

return M
