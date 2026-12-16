--- The three layers (design §9.1) and the policy file's lifecycle (§9.3):
--- read on first need, re-read on FocusGained, before every write and when
--- asked; damage, a newer version or an unreadable file apply the last good
--- copy and refuse actions; writes merge into a fresh read.
local policy = require("snipdex.policy")
local catalog = require("snipdex.catalog")

local M = {}

local S = {
  path = nil,        ---@type string|false|nil
  host_defaults = nil,
  host_config = nil,
  doc = nil,         -- the last read
  gen = 0,           -- bumped whenever the records in force change
  records = nil,     -- all layers, cached
  built_for = nil,   -- "<catalog version>:<gen>" the cache was built for
  host_invalid = {}, -- layer-2 records that did not validate
  notified = {},     -- once-per-session notices: kind .. "\0" .. item
}

--- Emit a notice once per (kind, item) per session (§14).
---@param kind string
---@param item string
---@param data table?
function M.notice(kind, item, data)
  local key = kind .. "\0" .. item
  if S.notified[key] then return end
  S.notified[key] = true
  pcall(vim.api.nvim_exec_autocmds, "User", { pattern = "SnipdexNotice",
    data = vim.tbl_extend("force", { kind = kind, items = { item } }, data or {}) })
end

--- One notice for every item not yet announced this session: `list` holds
--- `{ key, value }`; the event's `items` are the new values. Nothing is
--- emitted when all were announced.
---@param kind string
---@param list { key: string, value: any }[]
---@param data table?
function M.notice_batch(kind, list, data)
  local fresh = {}
  for _, it in ipairs(list) do
    local key = kind .. "\0" .. it.key
    if not S.notified[key] then
      S.notified[key] = true
      fresh[#fresh + 1] = it.value
    end
  end
  if #fresh == 0 then return end
  pcall(vim.api.nvim_exec_autocmds, "User", { pattern = "SnipdexNotice",
    data = vim.tbl_extend("force", { kind = kind, items = fresh }, data or {}) })
end

---@param opts { path: string|false|nil, host_defaults: function?, host_config: table? }
function M.configure(opts)
  S.path = opts.path
  S.host_defaults = opts.host_defaults
  S.host_config = opts.host_config or {}
  S.doc, S.records, S.built_for = nil, nil, nil
  S.gen = S.gen + 1
end

function M.path() return S.path end

local function records_text(doc)
  if not doc then return "" end
  local list = (doc.status == "ok" or doc.status == "absent") and doc.records or doc.applied or {}
  local parts = {}
  for _, r in ipairs(list) do parts[#parts + 1] = policy.encode_record(r) end
  table.sort(parts)
  return doc.status .. "\n" .. table.concat(parts, "\n")
end

--- Read the policy file again. Bumps the generation when what is in force
--- changed. Returns the doc.
---@return table
function M.reread()
  local doc = policy.read(S.path or false)
  local before = records_text(S.doc)
  S.doc = doc
  if records_text(doc) ~= before then
    S.gen = S.gen + 1
    S.records = nil
  end
  -- Once per damage: the same damage read again is not announced again.
  if doc.status == "damaged" then
    local e = doc.err or {}
    M.notice("damaged", ("%s:%s:%s:%s"):format(S.path, e.line or "", e.col or "", e.msg or ""),
      { path = S.path, line = e.line, col = e.col, msg = e.msg, conflict = doc.conflict })
  elseif doc.status == "newer" then
    M.notice("damaged", ("%s:newer:%s"):format(S.path, doc.version), { path = S.path, newer = true, version = doc.version })
  elseif doc.status == "unreadable" then
    M.notice("damaged", ("%s:unreadable"):format(S.path), { path = S.path, msg = doc.err and doc.err.msg })
  end
  return doc
end

--- The current doc, reading it on first need.
---@return table
function M.doc()
  return S.doc or M.reread()
end

-- Layer 3: the file's records, or the last good copy's.
local function layer3()
  local doc = M.doc()
  if doc.status == "ok" or doc.status == "absent" then return doc.records end
  if doc.status == "disabled" then return {} end
  return doc.applied or {}
end

--- Every record in force, each with `layer` (1 author, 2 host, 3 file).
---@return table[]
function M.records()
  local key = catalog.version() .. ":" .. S.gen
  if S.records and S.built_for == key then return S.records end
  local out = {}
  -- 1. Author: a manifest's default-off collections.
  for _, c in ipairs(catalog.list()) do
    if c.default == "off" then
      out[#out + 1] = { collection = c.id, state = "off", level = 2, layer = 1 }
    end
  end
  -- 2. Host defaults, built from this machine's config.
  S.host_invalid = {}
  if type(S.host_defaults) == "function" then
    local ok, list = pcall(S.host_defaults, catalog.list(), S.host_config)
    if ok and type(list) == "table" then
      for _, raw in ipairs(list) do
        local r, why = policy.validate(raw)
        if r then
          r.layer = 2
          out[#out + 1] = r
        else
          S.host_invalid[#S.host_invalid + 1] = { record = raw, reason = why }
        end
      end
    end
  end
  -- 3. Yours.
  for _, r in ipairs(layer3()) do
    local c = vim.deepcopy(r)
    c.layer = 3
    out[#out + 1] = c
  end
  S.records, S.built_for = out, key
  return out
end

--- A number that changes whenever the records in force may have.
function M.generation() return catalog.version() * 100000 + S.gen end

--- Why an action cannot be saved now, if it cannot (§9.3 refusals).
---@return string? cause, table? detail
function M.refusal()
  if not S.path then return "no_file" end
  local doc = M.reread()
  if doc.status == "damaged" then return "damaged", doc.err end
  if doc.status == "newer" then return "newer", { version = doc.version } end
  if doc.status == "unreadable" then return "unreadable", doc.err end
  local ok, why = policy.writable(S.path)
  if not ok then
    M.notice("not_writable", tostring(S.path), { msg = why })
    return "not_writable", { msg = why }
  end
end

--- Apply a change to a fresh read of the file and write it once: `remove`
--- records (by selector and state), `add` records, and add `hashes` to
--- `migrated` (the converter's, in the same write as its records, §17).
--- Returns ok, error.
---@param remove table[]
---@param add table[]
---@param hashes string[]?
---@return boolean, string?
function M.write(remove, add, hashes)
  local doc = M.reread()
  if doc.status ~= "ok" and doc.status ~= "absent" then return false, doc.status end
  local keep = {}
  for _, r in ipairs(doc.records) do
    local drop = false
    for _, x in ipairs(remove) do
      if policy.same_selector(r, x) and r.state == x.state then drop = true break end
    end
    if not drop then keep[#keep + 1] = r end
  end
  for _, a in ipairs(add) do
    local exists = false
    for _, r in ipairs(keep) do
      if policy.same_selector(r, a) and r.state == a.state then exists = true break end
    end
    if not exists then
      local clean = {}
      for _, f in ipairs(policy.FIELDS) do clean[f] = a[f] end
      clean.extra = a.extra
      keep[#keep + 1] = clean
    end
  end
  -- A copy: the cached doc must stay what was read, so the re-read below
  -- sees the change.
  local migrated = vim.deepcopy(doc.migrated or {})
  for _, h in ipairs(hashes or {}) do
    if not vim.tbl_contains(migrated, h) then migrated[#migrated + 1] = h end
  end
  local out = { migrated = migrated, records = keep, invalid = doc.invalid, unknown = doc.unknown }
  local text = policy.encode(out)
  if doc.text == text then return true end
  local ok, err = policy.write_text(S.path, text)
  if not ok then return false, err end
  M.reread()
  return true
end

--- Layer-2 records that did not validate, for health.
function M.host_invalid() return S.host_invalid end

function M._reset()
  S.doc, S.records, S.built_for, S.notified = nil, nil, nil, {}
  S.gen = S.gen + 1
end

return M
