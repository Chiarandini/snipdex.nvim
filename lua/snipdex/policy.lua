--- The policy file (design §9.3): records, their validation, the
--- deterministic encoding, reading (damaged, newer, unreadable, last good
--- copy) and writing (merged into a fresh read, through a symlink, atomic).
local J = require("snipdex.json")

local M = {}

M.VERSION = 1
--- Fields in writing order (§9.3).
M.FIELDS = { "tier", "collection", "file", "name", "trigger", "nth", "hint", "ft", "kind", "state" }
local KNOWN = {}
for _, f in ipairs(M.FIELDS) do KNOWN[f] = true end
local TIERS = { user = true, curated = true, plugin = true }
--- The selector fields: equality and sorting use these (§9.3).
local SELECTOR = { "tier", "collection", "file", "name", "trigger", "nth", "ft", "kind" }

local function nonempty(v) return type(v) == "string" and v ~= "" end
local function posint(v) return type(v) == "number" and v >= 1 and v == math.floor(v) end

--- Validate a decoded record. Returns the record (fields copied, `level`
--- set, `extra` holding `_` fields by key) or nil and why.
---@param obj any decoded value
---@param node table? its parse node, for `_` fields' text and repeated keys
---@param text string? the document, for `_` fields' text
---@return table? rec, string? why
function M.validate(obj, node, text)
  if type(obj) ~= "table" or obj == J.NULL or J.is_float(obj) or (node and node.kind ~= "object") then
    return nil, "not an object"
  end
  if node and node.dup then return nil, "a field given twice" end
  local rec, extra = {}, {}
  for k, v in pairs(obj) do
    if type(k) ~= "string" then return nil, "not an object" end
    if k:sub(1, 1) == "_" then
      extra[k] = true
    elseif not KNOWN[k] then
      return nil, "unknown field " .. k
    else
      rec[k] = v
    end
  end
  if node and text then
    for _, m in ipairs(node.members) do
      if m.key:sub(1, 1) == "_" then extra[m.key] = J.minify(text, m.node) end
      if m.key == "hint" and m.node.dup then return nil, "a field given twice" end
    end
  else
    for k in pairs(extra) do extra[k] = J.encode(obj[k]) end
  end
  if rec.state ~= "on" and rec.state ~= "off" then return nil, "state must be on or off" end
  if (rec.tier ~= nil) == (rec.collection ~= nil) then return nil, "exactly one of tier and collection" end
  if rec.tier ~= nil and not TIERS[rec.tier] then return nil, "unknown tier" end
  if rec.collection ~= nil and not nonempty(rec.collection) then return nil, "bad collection" end
  for _, f in ipairs({ "file", "name", "trigger", "ft" }) do
    if rec[f] ~= nil and not nonempty(rec[f]) then return nil, "bad " .. f end
  end
  if rec.tier and (rec.file or rec.name or rec.trigger or rec.nth or rec.hint) then
    return nil, "a tier record names no file or snippet"
  end
  if rec.file and (rec.file:find("\\", 1, true) or rec.file:sub(1, 1) == "/" or rec.file:find("%.%.")) then
    return nil, "bad file"
  end
  if rec.nth ~= nil and not posint(rec.nth) then return nil, "bad nth" end
  if (rec.trigger ~= nil) ~= (rec.nth ~= nil) then return nil, "trigger and nth go together" end
  if rec.trigger and rec.name then return nil, "name or trigger, not both" end
  if rec.trigger and not rec.file then return nil, "a position needs a file" end
  if rec.hint ~= nil then
    local h = rec.hint
    if type(h) ~= "table" or not rec.name or not rec.file or not nonempty(h.trigger) or not posint(h.nth)
      or vim.tbl_count(h) ~= 2 then
      return nil, "bad hint"
    end
    rec.hint = { trigger = h.trigger, nth = h.nth }
  end
  if rec.ft == "all" then return nil, "ft all is written as no ft" end
  if rec.kind ~= nil then
    if rec.kind ~= "auto" then return nil, "unknown kind" end
    if rec.file or rec.name or rec.trigger then return nil, "kind is for tier and collection records" end
  end
  rec.level = rec.tier and 1 or (rec.name or rec.trigger) and 4 or rec.file and 3 or 2
  rec.extra = next(extra) and extra or nil
  return rec
end

--- A record's canonical line.
---@param rec table
---@return string
function M.encode_record(rec)
  local parts = {}
  for _, f in ipairs(M.FIELDS) do
    local v = rec[f]
    if v ~= nil then
      local enc
      if f == "hint" then
        enc = J.object({ { "trigger", v.trigger }, { "nth", v.nth } })
      elseif type(v) == "number" then
        enc = J.integer(v)
      else
        enc = J.string(v)
      end
      parts[#parts + 1] = J.string(f) .. ":" .. enc
    end
  end
  if rec.extra then
    local keys = vim.tbl_keys(rec.extra)
    table.sort(keys, J.byte_lt)
    for _, k in ipairs(keys) do parts[#parts + 1] = J.string(k) .. ":" .. rec.extra[k] end
  end
  return "{" .. table.concat(parts, ",") .. "}"
end

--- Whether two records name the same selector: target fields, ft, kind.
function M.same_selector(a, b)
  for _, f in ipairs(SELECTOR) do
    if a[f] ~= b[f] then return false end
  end
  return true
end

-- The sort tuple of a record, valid or not: each selector field when it
-- has its expected type, else absent.
local function tuple(fields)
  local t = {}
  for i, f in ipairs(SELECTOR) do
    local v = fields and fields[f]
    if f == "nth" then
      t[i] = type(v) == "number" and v or nil
    else
      t[i] = type(v) == "string" and v or nil
    end
  end
  t.state = fields and type(fields.state) == "string" and fields.state or nil
  return t
end

local function cmp_val(a, b)
  if a == b then return 0 end
  if a == nil then return -1 end
  if b == nil then return 1 end
  if type(a) == "number" then return a < b and -1 or 1 end
  return J.byte_lt(a, b) and -1 or 1
end

-- Sort entries `{ fields, line }` by the tuple, then state, then line.
local function sort_entries(list)
  for _, e in ipairs(list) do e.tuple = e.tuple or tuple(e.fields) end
  table.sort(list, function(x, y)
    for i = 1, #SELECTOR do
      local c = cmp_val(x.tuple[i], y.tuple[i])
      if c ~= 0 then return c < 0 end
    end
    local c = cmp_val(x.tuple.state, y.tuple.state)
    if c ~= 0 then return c < 0 end
    return J.byte_lt(x.line, y.line)
  end)
end

--- The document as text (§9.3's normative layout).
---@param doc { migrated: string[], records: table[], invalid: table[], unknown: table[] }
---@return string
function M.encode(doc)
  local out = { "{", '  "version": ' .. M.VERSION .. "," }
  local migrated = vim.deepcopy(doc.migrated or {})
  table.sort(migrated, J.byte_lt)
  if #migrated == 0 then
    out[#out + 1] = '  "migrated": [],'
  else
    out[#out + 1] = '  "migrated": ['
    for i, h in ipairs(migrated) do out[#out + 1] = J.string(h) .. (i < #migrated and "," or "") end
    out[#out + 1] = "  ],"
  end
  local entries = {}
  for _, r in ipairs(doc.records or {}) do entries[#entries + 1] = { fields = r, line = M.encode_record(r) } end
  for _, r in ipairs(doc.invalid or {}) do entries[#entries + 1] = { fields = r.fields, line = r.raw } end
  sort_entries(entries)
  local unknown = vim.deepcopy(doc.unknown or {})
  table.sort(unknown, function(a, b) return J.byte_lt(a.key, b.key) end)
  local tail = #unknown > 0 and "," or ""
  if #entries == 0 then
    out[#out + 1] = '  "records": []' .. tail
  else
    out[#out + 1] = '  "records": ['
    for i, e in ipairs(entries) do out[#out + 1] = e.line .. (i < #entries and "," or "") end
    out[#out + 1] = "  ]" .. tail
  end
  for i, u in ipairs(unknown) do
    -- Kept verbatim: the key as written, the value minified.
    out[#out + 1] = "  " .. (u.key_raw or J.string(u.key)) .. ": " .. u.raw .. (i < #unknown and "," or "")
  end
  out[#out + 1] = "}"
  return table.concat(out, "\n") .. "\n"
end

local function line_of(text, pos)
  local n = 1
  for _ in text:sub(1, pos - 1):gmatch("\n") do n = n + 1 end
  return n
end

--- Parse a document. `status` is "ok", "damaged" (with `err`, and
--- `conflict` when merge markers are present) or "newer".
---@param text string
---@return table doc
function M.decode(text)
  local doc = { status = "ok", migrated = {}, records = {}, invalid = {}, unknown = {} }
  if text:find("^<<<<<<< ") or text:find("\n<<<<<<< ") or text:find("\n>>>>>>> ") then
    local pos = text:find("<<<<<<< ", 1, true) or 1
    doc.status, doc.conflict = "damaged", true
    doc.err = { msg = "merge conflict markers", line = line_of(text, pos), col = 1 }
    return doc
  end
  local root, err = J.parse(text)
  if not root then
    doc.status, doc.err = "damaged", err
    return doc
  end
  if root.kind ~= "object" then
    doc.status, doc.err = "damaged", { msg = "not a JSON object", line = 1, col = 1 }
    return doc
  end
  local members = {}
  for _, m in ipairs(root.members) do
    if members[m.key] then
      doc.status, doc.err = "damaged", { msg = "member " .. m.key .. " given twice", line = line_of(text, m.node.s), col = 1 }
      return doc
    end
    members[m.key] = m.node
  end
  local v = members.version
  if not v then
    doc.status, doc.err = "damaged", { msg = "no version", line = 1, col = 1 }
    return doc
  end
  if v.kind ~= "integer" or v.value < 1 then
    doc.status, doc.err = "damaged", { msg = "bad version", line = line_of(text, v.s), col = 1 }
    return doc
  end
  doc.version = v.value
  if v.value > M.VERSION then
    doc.status = "newer"
    return doc
  end
  local mg = members.migrated
  if mg then
    if mg.kind ~= "array" then
      doc.status, doc.err = "damaged", { msg = "migrated is not a list", line = line_of(text, mg.s), col = 1 }
      return doc
    end
    for _, it in ipairs(mg.items) do
      if it.kind ~= "string" then
        doc.status, doc.err = "damaged", { msg = "migrated holds a non-string", line = line_of(text, it.s), col = 1 }
        return doc
      end
      doc.migrated[#doc.migrated + 1] = it.value
    end
  end
  local rs = members.records
  if rs then
    if rs.kind ~= "array" then
      doc.status, doc.err = "damaged", { msg = "records is not a list", line = line_of(text, rs.s), col = 1 }
      return doc
    end
    for _, it in ipairs(rs.items) do
      local rec, why = M.validate(it.value, it, text)
      local line = line_of(text, it.s)
      if rec then
        rec.line = line
        doc.records[#doc.records + 1] = rec
      else
        local fields = it.kind == "object" and it.value or nil
        doc.invalid[#doc.invalid + 1] = { raw = J.minify(text, it), fields = fields, line = line, reason = why }
      end
    end
  end
  for _, m in ipairs(root.members) do
    if m.key ~= "version" and m.key ~= "migrated" and m.key ~= "records" then
      doc.unknown[#doc.unknown + 1] = { key = m.key, key_raw = m.key_raw, raw = J.minify(text, m.node) }
    end
  end
  return doc
end

-- Files ---------------------------------------------------------------------

local function read_file(path)
  local fd, err = io.open(path, "rb")
  if not fd then return nil, err end
  local text = fd:read("*a")
  fd:close()
  return text
end

local function last_good_path()
  return vim.fn.stdpath("state") .. "/snipdex/last-good-policy.json"
end

--- Read the policy file. Returns a doc with `status`: "ok", "absent",
--- "disabled", "damaged", "newer" or "unreadable". When not "ok"/"absent",
--- `applied` holds the last good copy's records (§9.3).
---@param path string|false
---@return table doc
function M.read(path)
  if not path then return { status = "disabled", migrated = {}, records = {}, invalid = {}, unknown = {} } end
  local st = vim.uv.fs_stat(path)
  if not st then
    local dangling = vim.uv.fs_lstat(path) ~= nil
    local doc = { status = dangling and "unreadable" or "absent", migrated = {}, records = {}, invalid = {}, unknown = {},
      err = dangling and { msg = "a symlink to nothing", line = 1, col = 1 } or nil }
    if dangling then doc.applied = M.last_good() end
    return doc
  end
  local text, err = read_file(path)
  if not text then
    return { status = "unreadable", err = { msg = tostring(err), line = 1, col = 1 }, migrated = {}, records = {},
      invalid = {}, unknown = {}, applied = M.last_good() }
  end
  local doc = M.decode(text)
  doc.text = text
  if doc.status == "ok" then
    M.save_last_good(text)
  else
    doc.applied = M.last_good()
  end
  return doc
end

--- The last good copy's records, or an empty list.
function M.last_good()
  local text = read_file(last_good_path())
  if not text then return {} end
  local doc = M.decode(text)
  return doc.status == "ok" and doc.records or {}
end

function M.save_last_good(text)
  local p = last_good_path()
  if read_file(p) == text then return end
  vim.fn.mkdir(vim.fs.dirname(p), "p")
  local fd = io.open(p, "wb")
  if fd then
    fd:write(text)
    fd:close()
  end
end

--- Where a write lands: the real path through a symlink, so a stow-style
--- link stays a link (§9.3).
---@param path string
---@return string
function M.target(path)
  return vim.uv.fs_realpath(path) or path
end

--- Whether the file can be written: its directory, and the file itself
--- when it exists.
---@param path string|false
---@return boolean, string?
function M.writable(path)
  if not path then return false, "no file" end
  local target = M.target(path)
  local dir = vim.fs.dirname(target)
  if not vim.uv.fs_stat(dir) then return false, "the config directory does not exist" end
  if not vim.uv.fs_access(dir, "W") then return false, "the config directory is read-only" end
  if vim.uv.fs_stat(target) and not vim.uv.fs_access(target, "W") then return false, "the file is read-only" end
  return true
end

--- Write text atomically beside the real path, then rename into place.
---@param path string
---@param text string
---@return boolean, string?
function M.write_text(path, text)
  local target = M.target(path)
  local tmp = ("%s.snipdex-%d.tmp"):format(target, vim.uv.os_getpid())
  local fd, err = io.open(tmp, "wb")
  if not fd then return false, tostring(err) end
  fd:write(text)
  fd:close()
  local ok, rerr = vim.uv.fs_rename(tmp, target)
  if not ok then
    os.remove(tmp)
    return false, tostring(rerr)
  end
  M.save_last_good(text)
  return true
end

return M
