--- `snippet-collections.json` (design §6.3): a plugin declares its
--- collections, which are then the only ones snipdex discovers for it.
---
--- Compatibility: `version` changes only for an incompatible change, so an
--- unknown or missing one skips the whole plugin. Unknown fields are
--- ignored. A bad entry is skipped alone, with a note, never the plugin.
local jsonc = require("snipdex.jsonc")

local M = {}

M.FILE = "snippet-collections.json"
M.VERSION = 1

local ID = "^[A-Za-z0-9._-]+$"

-- Absolute, home-relative or escaping its plugin. `~` is refused here
-- because vim.fs.normalize expands it even with expand_env off.
local function bad_path(p)
  return type(p) ~= "string" or p == "" or p:sub(1, 1) == "/" or p:sub(1, 1) == "~"
    or p:match("^%a:[/\\]") ~= nil or ("/" .. p .. "/"):find("/../", 1, true) ~= nil
end

---@class snipdex.ManifestEntry
---@field id string? nil for the main collection
---@field label string?
---@field format "lua"|"vscode"
---@field path string relative to the plugin root; "." is the root itself
---@field default "on"|"off"

---@class snipdex.Manifest
---@field name string? replaces the install name
---@field entries snipdex.ManifestEntry[]
---@field notes string[] one line per skipped entry or ignored problem
---@field skipped_ids string[] ids of entries skipped for a format this snipdex does not know: their records read pending
---@field skipped_main boolean? an id-less entry was skipped so: the main collection's missing files read pending

--- Parse a manifest's text. Returns nil and a reason when the whole plugin
--- must be skipped (malformed file, missing or unknown version).
---@param text string
---@return snipdex.Manifest?, string?
function M.parse(text)
  local data, err = jsonc.decode(text)
  if type(data) ~= "table" then return nil, "malformed: " .. tostring(err or "not an object") end
  if data.version == nil then return nil, "no version" end
  if data.version ~= M.VERSION then return nil, ("unknown version %s"):format(tostring(data.version)) end
  local out = { entries = {}, notes = {} }
  if data.name ~= nil then
    if type(data.name) == "string" and data.name:match(ID) then
      out.name = data.name
    else
      out.notes[#out.notes + 1] = ("name %s is not [A-Za-z0-9._-]+; the install name is used"):format(vim.inspect(data.name))
    end
  end
  if type(data.collections) ~= "table" or not vim.islist(data.collections) then
    return nil, "collections is not a list"
  end
  -- One entry without id per format: together they are the main
  -- collection, as a plugin's conventions are (a package.json at the root
  -- beside luasnippets/). Paths overlap only within a format.
  local ids, paths, main = {}, { lua = {}, vscode = {} }, {}
  out.skipped_ids = {}
  for i, e in ipairs(data.collections) do
    local function skip(why) out.notes[#out.notes + 1] = ("entry %d skipped: %s"):format(i, why) end
    if type(e) ~= "table" then skip("not an object")
    elseif e.format ~= "lua" and e.format ~= "vscode" then
      skip("unknown format " .. vim.inspect(e.format))
      -- A format a later snipdex knows: its records wait for it.
      if type(e.id) == "string" and e.id:match(ID) then
        out.skipped_ids[#out.skipped_ids + 1] = e.id
      elseif e.id == nil then
        out.skipped_main = true
      end
    elseif bad_path(e.path) then skip("bad path " .. vim.inspect(e.path))
    elseif e.id ~= nil and (type(e.id) ~= "string" or not e.id:match(ID)) then skip("bad id " .. vim.inspect(e.id))
    elseif e.default ~= nil and e.default ~= "on" and e.default ~= "off" then skip("bad default " .. vim.inspect(e.default))
    elseif e.id == nil and main[e.format] then skip("a second entry without id for format " .. e.format)
    elseif e.id == nil and main.default and main.default ~= (e.default or "on") then
      skip("the main collection's entries differ in default")
    elseif e.id ~= nil and ids[e.id] then skip("duplicate id " .. e.id)
    else
      local norm = vim.fs.normalize(e.path, { expand_env = false })
      local overlap
      for p in pairs(paths[e.format]) do
        if norm == p or vim.startswith(norm, p .. "/") or vim.startswith(p, norm .. "/") or p == "." or norm == "." then
          overlap = p
        end
      end
      -- One directory is one root, whatever the format: the same path for
      -- two formats would give its files two collections.
      local other = e.format == "lua" and "vscode" or "lua"
      if not overlap and paths[other][norm] then overlap = norm .. " (" .. other .. ")" end
      if overlap then skip("path overlaps " .. overlap)
      else
        paths[e.format][norm] = true
        if e.id == nil then
          main[e.format] = true
          main.default = e.default or "on"
        else
          ids[e.id] = true
        end
        out.entries[#out.entries + 1] = {
          id = e.id, label = type(e.label) == "string" and e.label or nil,
          format = e.format, path = norm, default = e.default or "on",
        }
      end
    end
  end
  return out
end

--- Read a plugin's manifest. Returns nil (no manifest), or the manifest,
--- or false plus a reason (present but the plugin is skipped).
---@param dir string
---@return snipdex.Manifest|false|nil, string?
function M.read(dir)
  local path = dir .. "/" .. M.FILE
  if not vim.uv.fs_stat(path) then return nil end
  local ok, lines = pcall(vim.fn.readfile, path)
  if not ok then return false, "cannot read " .. path end
  local m, why = M.parse(table.concat(lines, "\n"))
  if not m then return false, why end
  return m
end

return M
