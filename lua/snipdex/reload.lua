--- Plugin changes and removed files (design §8.4): one pass per event-loop
--- tick after lazy.nvim installs, updates, syncs, cleans or restores
--- (`:Lazy sync` alone fires four events), and on FocusGained for your
--- roots. Changed files reload; a file that no longer exists has its loaded
--- snippets invalidated; copies are checked again.
local intake = require("snipdex.intake")
local catalog = require("snipdex.catalog")

local M = {}

local function stamp(path)
  local st = vim.uv.fs_stat(path)
  return st and (st.mtime.sec .. "." .. st.mtime.nsec .. ":" .. st.size) or nil
end

--- One pass over the files loaded so far; `only_user` limits it to your roots.
---@param only_user boolean?
---@return { reloaded: string[], removed: string[] }
function M.pass(only_user)
  local out = { reloaded = {}, removed = {} }
  -- A file loaded for several filetypes has one load set per filetype:
  -- all of them are judged together.
  local by_path, order = {}, {}
  for _, set in pairs(intake.sets()) do
    local path = set.cpath
    local col = path and catalog.get(set.collection)
    if path and (not only_user or (col and col.tier == "user")) then
      if not by_path[path] then
        by_path[path] = {}
        order[#order + 1] = path
      end
      table.insert(by_path[path], set)
    end
  end
  table.sort(order)
  for _, path in ipairs(order) do
    local sets = by_path[path]
    local now = stamp(path)
    if not now then
      -- Gone: every loaded instance of it is invalidated; nothing is stopped.
      for _, set in ipairs(sets) do
        for _, inst in ipairs(set.insts) do
          if intake.alive(inst) then
            pcall(function() inst:invalidate() end)
            intake.touch_instance(inst)
          end
        end
      end
      out.removed[#out.removed + 1] = path
    else
      local changed = false
      for _, set in ipairs(sets) do
        if now ~= set.stamp then changed = true end
      end
      if changed then
        local ok = pcall(require("luasnip.loaders").reload_file, path)
        if ok then out.reloaded[#out.reloaded + 1] = path end
      end
    end
  end
  if not only_user then catalog.rescan() end
  require("snipdex.copies").schedule_check()
  return out
end

local scheduled = nil -- nil, or whether the pass may stay limited to your roots
--- Schedule one pass for this tick, however many events ask; a full pass
--- when any of them asked for one.
function M.schedule(only_user)
  if scheduled ~= nil then
    scheduled = scheduled and only_user == true
    return
  end
  scheduled = only_user == true
  vim.schedule(function()
    local limited = scheduled
    scheduled = nil
    pcall(M.pass, limited)
  end)
end

return M
