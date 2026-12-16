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
  local seen, out = {}, { reloaded = {}, removed = {} }
  for _, set in pairs(intake.sets()) do
    local path = set.cpath
    if path and not seen[path] then
      local col = catalog.get(set.collection)
      if not only_user or (col and col.tier == "user") then
        seen[path] = true
        local now = stamp(path)
        if not now then
          -- Gone: its loaded instances are invalidated; nothing is stopped.
          for _, inst in ipairs(set.insts) do
            if intake.alive(inst) then
              pcall(function() inst:invalidate() end)
              intake.touch_instance(inst)
            end
          end
          out.removed[#out.removed + 1] = path
        elseif now ~= set.stamp then
          local ok = pcall(require("luasnip.loaders").reload_file, path)
          if ok then out.reloaded[#out.reloaded + 1] = path end
        end
      end
    end
  end
  if not only_user then catalog.rescan() end
  require("snipdex.copies").schedule_check()
  return out
end

local scheduled = false
--- Schedule one pass for this tick, however many events ask.
function M.schedule(only_user)
  if scheduled then return end
  scheduled = true
  vim.schedule(function()
    scheduled = false
    pcall(M.pass, only_user)
  end)
end

return M
