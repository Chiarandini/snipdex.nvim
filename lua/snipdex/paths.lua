--- Paths made comparable (design §7.1).
---
--- Roots and call-stack frames go through `fs_realpath`. A file's path is
--- made comparable by root-prefix replacement instead: if it starts with a
--- root's as-given or real path, that prefix becomes the root's real path
--- and the rest is never resolved. That is what LuaSnip records for a
--- scanned file (the real root plus the unresolved rest), it keeps per-file
--- symlinks and symlinked `<ft>/` directories inside their root, and it
--- works for a file that has just been deleted.
local M = {}

local real_cache = {}

--- `fs_realpath`, cached. nil when the path does not exist.
---@param p string
---@return string?
function M.real(p)
  local hit = real_cache[p]
  if hit ~= nil then return hit or nil end
  local r = vim.uv.fs_realpath(p)
  real_cache[p] = r or false
  return r
end

-- comparable()'s answers, until the roots change. It is asked for the
-- same few hundred paths many times over (every collection root, on every
-- locate), and each answer walks every root.
local comparable_cache = {}

--- Forget cached real paths (a root created late, a plugin removed).
function M.forget()
  real_cache = {}
  comparable_cache = {}
end

--- Known roots: as-given and real spellings, longest first.
local roots = {}

--- Register a root under both spellings.
---@param given string
function M.add_root(given)
  given = vim.fs.normalize(given)
  local real = M.real(given)
  for _, r in ipairs(roots) do
    if r.given == given then
      if real and r.real ~= real then
        r.real = real
        comparable_cache = {}
      end
      return
    end
  end
  roots[#roots + 1] = { given = given, real = real }
  table.sort(roots, function(a, b) return #a.given > #b.given end)
  comparable_cache = {}
end

--- Resolve roots that did not exist when added and now do (§7.1). True
--- when any did.
---@return boolean
function M.refresh_missing()
  local changed = false
  for _, r in ipairs(roots) do
    if not r.real then
      real_cache[r.given] = nil
      local real = M.real(r.given)
      if real then
        r.real = real
        changed = true
      end
    end
  end
  if changed then comparable_cache = {} end
  return changed
end

--- Re-resolve roots that did not exist when added.
function M.refresh_roots()
  M.forget()
  for _, r in ipairs(roots) do r.real = M.real(r.given) or r.real end
end

local function strip(p) return (p:gsub("/+$", "")) end

-- One replacement: the longest root prefix, by either spelling, becomes
-- that root's real path.
local function replace_once(p)
  local best, best_root
  for _, r in ipairs(roots) do
    for _, prefix in ipairs({ r.given, r.real }) do
      if prefix then
        prefix = strip(prefix)
        if p == prefix or vim.startswith(p, prefix .. "/") then
          if not best or #prefix > #best then
            best, best_root = prefix, (r.real or r.given)
          end
        end
      end
    end
  end
  if not best then return p, nil end
  return strip(best_root) .. p:sub(#best + 1), strip(best_root)
end

--- A file's path, comparable across spellings, and the root it lies under.
--- Replacement repeats while it changes anything, for a root nested in
--- another and reached through the outer one's other spelling (a symlinked
--- `luasnippets/` inside a plugin directory under `/tmp`, say).
---@param p string
---@return string comparable
---@return string? root the root's real path (or as-given, if it has none yet)
function M.comparable(p)
  local hit = comparable_cache[p]
  if hit then return hit[1], hit[2] end
  local given = p
  p = vim.fs.normalize(p)
  local root
  for _ = 1, 8 do
    local q, r = replace_once(p)
    if r then root = r end
    if q == p then break end
    p = q
  end
  comparable_cache[given] = { p, root }
  return p, root
end

--- `p` relative to `root`, with `/` separators; nil when outside it.
---@param p string a comparable path
---@param root string a comparable root
---@return string?
function M.relative(p, root)
  root = strip(root)
  if vim.startswith(p, root .. "/") then return p:sub(#root + 2) end
  return nil
end

--- For tests.
function M._reset() roots = {}; M.forget() end

return M
