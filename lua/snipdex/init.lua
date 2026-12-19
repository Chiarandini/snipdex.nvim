--- snipdex.nvim: one index of every snippet you have, whoever wrote it, and
--- one place to say which you want.
---
--- Under construction. The design is NoetherVim's docs/design/snippets.md;
--- the public API (§14 there) arrives phase by phase. Phases 1-2: setup,
--- attach, active, claims, add_user_root, load, collections, snippets, set,
--- visible_id, is_pattern, audit.
local M = {}

M.version = "0.0.0"

---@class snipdex.Opts
---@field user_root? string|false nil: stdpath("config").."/LuaSnip"; false: none
---@field policy_file? string|false nil: stdpath("config").."/snippet-policy.json"; false: none
---@field host_config? fun(): table `{ tiers = {}, third_party = {} }`
---@field host_defaults? fun(catalog: table, host_config: table): table[]
---@field curated? string[] exact ids, or `<plugin>/*`
---@field protect_files? boolean

local S = {
  active = false,
  opts = nil, ---@type snipdex.Opts?
  ensured = false,
  attached = false,
  registered = {}, -- "<collection>\0<format>" -> true
}

local function catalog() return require("snipdex.catalog") end
local function intake() return require("snipdex.intake") end
local function identity() return require("snipdex.identity") end
local function store() return require("snipdex.store") end
local function state() return require("snipdex.state") end

-- What setup() defers until first needed (§6.5): the host config's tiers,
-- and your config root.
local function ensure()
  if S.ensured then return end
  S.ensured = true
  local opts = S.opts or {}
  local host = {}
  if type(opts.host_config) == "function" then
    local ok, r = pcall(opts.host_config)
    if ok and type(r) == "table" then host = r end
  end
  catalog().configure({ curated = opts.curated, tiers = host.tiers })
  local uroot = opts.user_root
  if uroot == nil then uroot = vim.fn.stdpath("config") .. "/LuaSnip" end
  require("snipdex.copies").configure({ user_root = uroot })
  local path = opts.policy_file
  if path == nil then path = vim.fn.stdpath("config") .. "/snippet-policy.json" end
  store().configure({ path = path, host_defaults = opts.host_defaults, host_config = host })
  local root = opts.user_root
  if root == nil then root = vim.fn.stdpath("config") .. "/LuaSnip" end
  if root then catalog().add_user_root(root, false) end
end

-- A collection off as a whole (§8.3): every catalog (file, filetype) pair
-- resolves off at collection level or broader, defaults included, and no
-- more specific record turns something in it on.
local function off_as_whole(c)
  if intake().stood_down() then return false end
  local pairs_ = require("snipdex.actions").served_pairs({ collection = c.id })
  if #pairs_ == 0 then return false end
  for _, m in ipairs(pairs_) do
    local ctx = state().context({ F = { m.ft }, E = { m.ft } })
    if state().resolve_pair(m, ctx, 2).state == "on" then return false end
  end
  for _, r in ipairs(store().records()) do
    if r.collection == c.id and r.level >= 3 and r.state == "on" then return false end
  end
  return true
end

-- Register one collection with LuaSnip's loader for each of its formats
-- (§8.3). Your roots watch a root that does not exist yet, and every
-- running instance; plugin roots load as LuaSnip's lazy loaders do. `paths`
-- is never nil: a nil `paths` scans the whole runtimepath.
local function register(c)
  if not (S.preview and S.preview[c.id]) and off_as_whole(c) then
    S.held_back = S.held_back or {}
    S.held_back[c.id] = true
    return
  end
  if S.held_back then S.held_back[c.id] = nil end
  for fmt, root in pairs(c.roots) do
    local key = c.id .. "\0" .. fmt
    if not S.registered[key] then
      S.registered[key] = true
      if fmt == "lua" then
        local from_lua = require("luasnip.loaders.from_lua")
        if c.tier == "user" then
          from_lua.lazy_load({ paths = {}, lazy_paths = { root },
            fs_event_providers = { autocmd = true, libuv = true } })
        elseif vim.uv.fs_stat(root) then
          from_lua.lazy_load({ paths = { root }, fs_event_providers = { autocmd = true } })
        end
      elseif fmt == "vscode" and vim.uv.fs_stat(root) then
        require("luasnip.loaders.from_vscode").lazy_load({ paths = { root },
          fs_event_providers = { autocmd = true } })
      end
    end
  end
end

local function register_all()
  for _, c in ipairs(catalog().list()) do register(catalog().get(c.id)) end
end

--- Whether a path has an extension one of LuaSnip's loaders reads: Lua,
--- VS Code JSON (`.json`, `.jsonc`, `.code-snippets`) or SnipMate.
---@param path string
---@return boolean
local function snippet_like(path)
  local ext = (path:match("%.([%w%-]+)$") or ""):lower()
  return ext == "lua" or ext == "json" or ext == "jsonc" or ext == "code-snippets" or ext == "snippets"
end

--- At startup. Cheap: it records options and registers autocommands.
---@param opts? snipdex.Opts
function M.setup(opts)
  S.opts = opts or {}
  S.active = true
  S.ensured = false
  local group = vim.api.nvim_create_augroup("snipdex", { clear = true })
  -- ls.cleanup() (§8.4): forget keys, keep originals, and re-register once
  -- LuaSnip's own cleanup, which runs after this event, is done.
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "LuasnipCleanup",
    callback = function()
      if not S.attached then return end
      intake().cleanup()
      vim.schedule(function()
        S.registered = {}
        register_all()
      end)
    end,
  })
  -- Another instance may have changed the policy file (§9.3); a file of
  -- yours may have gone (§8.4).
  vim.api.nvim_create_autocmd("FocusGained", {
    group = group,
    callback = function()
      if S.ensured then M.reread() end
      if S.attached then require("snipdex.reload").schedule(true) end
    end,
  })
  -- Plugins changed: one reload pass per tick (§8.4).
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = { "LazyInstall", "LazyUpdate", "LazySync", "LazyClean", "LazyRestore" },
    callback = function()
      if S.attached then require("snipdex.reload").schedule(false) end
    end,
  })
  -- UPSTREAM: removed when LuaSnip's write watcher matches a saved file
  -- by the path inside the root (docs/upstream/08-symlinked-file-write.md).
  -- A per-file symlink inside a root of yours (stow without folding,
  -- S65): LuaSnip's write watcher resolves the saved file to its target,
  -- outside the root, and never matches it; its libuv watcher catches the
  -- save only sometimes. Snipdex tells the watcher the path inside the
  -- root, which it does match.
  vim.api.nvim_create_autocmd("BufWritePost", {
    group = group,
    callback = function(ev)
      if not S.attached then return end
      pcall(function()
        local given = vim.fs.normalize(vim.fn.fnamemodify(ev.file, ":p"))
        local cpath = require("snipdex.paths").comparable(given)
        local c = catalog().locate(cpath)
        if c and c.tier == "user" and vim.uv.fs_realpath(given) ~= cpath then
          require("luasnip.loaders.fs_watchers").write_notify(cpath)
        end
      end)
    end,
  })
  -- File protection (§13), decided when a file is read.
  if S.opts.protect_files ~= false then
    vim.api.nvim_create_autocmd("BufReadPost", {
      group = group,
      callback = function(ev)
        -- Only a file LuaSnip's loaders read, or a plugin's package.json or
        -- manifest (JSON too), can be a snippet file. Anything else is left
        -- before snipdex loads its catalog: the file Neovim starts on is
        -- read during startup.
        if not snippet_like(ev.file) then return end
        ensure()
        if not S.indexed then
          S.indexed = true
          catalog().index_plugins()
        end
        require("snipdex.protect").apply(ev.buf)
      end,
    })
  end
end

--- Who owns a file (§13): "yours", "installed", "checkout" or nil, its
--- collection, and its file within the collection.
---@param path string
---@return string?, string?, string?
function M.access(path)
  ensure()
  return require("snipdex.protect").access(path)
end

--- Read the policy file again (on focus, when the picker opens), and load
--- any collection a change switched on.
function M.reread()
  ensure()
  store().reread()
  if S.attached then register_all() end
end

--- Whether setup() ran.
function M.active() return S.active end

-- Collections held back by default (§15.3): off in a filetype they serve,
-- or with autosnippets the gate holds, judged on layers 1 and 2 only. Each
-- is announced once per machine (notice `new_collection_off`); the
-- bookkeeping is snipdex's, in stdpath("state").
local function announced_path() return vim.fn.stdpath("state") .. "/snipdex/announced.json" end

function M._check_new_collections()
  if not S.attached or intake().stood_down() then return end
  local path = announced_path()
  local fd = io.open(path, "rb")
  local seen = {}
  if fd then
    local ok, list = pcall(vim.json.decode, fd:read("*a"))
    fd:close()
    for _, id in ipairs(ok and type(list) == "table" and list or {}) do seen[id] = true end
  end
  local defaults = vim.tbl_filter(function(r) return r.layer ~= 3 end, store().records())
  local items = {}
  state().with_records(defaults, function()
    local autos = {}
    intake().each(function(_, info)
      if info and info.kind == "autosnippets" then autos[info.collection] = true end
    end)
    for _, view in ipairs(catalog().list()) do
      if view.tier ~= "user" and not seen[view.id] then
        local off_in, held = {}, false
        for _, m in ipairs(require("snipdex.actions").served_pairs({ collection = view.id })) do
          if m.ft ~= "all" then
            local ctx = state().context({ F = { m.ft }, E = { m.ft, "all" } })
            if state().resolve_pair(m, ctx, 2).state == "off" then
              if not vim.tbl_contains(off_in, m.ft) then off_in[#off_in + 1] = m.ft end
            elseif autos[view.id] and not state().gate(view.tier, view.id, ctx, m.ft) then
              held = true
            end
          end
        end
        if #off_in > 0 or held then
          table.sort(off_in)
          items[#items + 1] = { id = view.id, off_in = off_in, autosnippets_held = held }
        end
      end
    end
  end)
  if #items == 0 then return end
  for _, it in ipairs(items) do seen[it.id] = true end
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local out = io.open(path, "wb")
  if out then
    local ids = vim.tbl_keys(seen)
    table.sort(ids)
    out:write(vim.json.encode(ids))
    out:close()
  end
  pcall(vim.api.nvim_exec_autocmds, "User", { pattern = "SnipdexNotice", modeline = false,
    data = { kind = "new_collection_off", items = items } })
end

--- From LuaSnip's config, before anything loads: attach the intake hook and
--- register every collection. When the checks fail, snipdex stands down
--- (§8.2): collections still load, and no state is applied.
---@return boolean attached, string? reason
function M.attach()
  if not S.active then M.setup({}) end
  ensure()
  catalog().discover_all()
  local copies = require("snipdex.copies")
  intake().link_of = copies.link_of
  -- A snippet file that fails to load is announced once (§8.4, S77).
  intake().on_change(function(_, what)
    -- Copies are checked when anything loads, on the next tick (§12.3).
    copies.schedule_check()
    if what and what.load_error then
      store().notice("refused", what.load_error, { reason = "load_error", path = what.load_error,
        msg = intake().load_errors()[what.load_error] })
    end
  end)
  -- The attach checks run first (§8.2); nothing that could raise runs
  -- before them, and what follows is guarded: snipdex stands down rather
  -- than raise into LuaSnip's config.
  local ok, why = intake().attach()
  if ok then
    local sok, serr = pcall(function()
      state().attach()
      state().set_replaced(copies.mark)
    end)
    if not sok then
      intake().stand_down("setting up state failed: " .. tostring(serr))
      ok, why = false, intake().stood_down()
    end
  end
  S.attached = true
  store().reread()
  register_all()
  -- Once the first loads are in, held-back collections are announced.
  vim.schedule(function() pcall(M._check_new_collections) end)
  intake().on_change(function()
    if not S.new_check_scheduled then
      S.new_check_scheduled = true
      vim.defer_fn(function()
        S.new_check_scheduled = false
        pcall(M._check_new_collections)
      end, 200)
    end
  end)
  if not ok then store().notice("stood_down", why or "?", { reason = why }) end
  return ok, why
end

--- True only when setup() ran and `dir` yields at least one collection
--- (§14). Discovers that plugin now if needed.
---@param dir string
---@return boolean
function M.claims(dir)
  if not S.active then return false end
  ensure()
  return catalog().claims(dir)
end

--- A root of yours (§6.4), `@user/<label>`; the label is derived from the
--- path when absent. Registered at once when snipdex is attached.
---@param spec { path: string, label?: string }
---@return string? id, string? reason
function M.add_user_root(spec)
  ensure()
  local c, why = catalog().add_user_root(spec.path or spec[1], spec.label)
  if not c then return nil, why end
  if S.attached then register(c) end
  return c.id
end

-- The filetypes of a context (§5): F (ft_func, before redirects, without
-- `all`) and E (redirected, `all` last), computed in the context's window.
local function context_fts(ctx)
  ctx = ctx or {}
  local util = require("luasnip.util.util")
  if ctx.F and ctx.E then return ctx.F, ctx.E end
  if ctx.ft then
    local E, seen = {}, {}
    for _, ft in ipairs(util.redirect_filetypes({ ctx.ft, "all" })) do
      if not seen[ft] then seen[ft], E[#E + 1] = true, ft end
    end
    return { ctx.ft }, E
  end
  local win = ctx.win or vim.api.nvim_get_current_win()
  -- nvim_win_call returns one value.
  local both = vim.api.nvim_win_call(win, function()
    return { vim.deepcopy(require("luasnip.session").config.ft_func()), util.get_snippet_filetypes() }
  end)
  return both[1], both[2]
end
M._context_fts = context_fts

--- The filetypes of a context (§5): F and E.
---@param ctx? table
---@return string[] F, string[] E
function M.filetypes(ctx) return context_fts(ctx) end

--- A copy's two sides for a diff: `{ mine, theirs, file, line }`.
function M.diff(copy_id) return require("snipdex.copies").diff(copy_id) end

--- Load a filetype as LuaSnip does on first entering a buffer of it. With a
--- collection held back (off as a whole, §8.3), it is registered first, so
--- its snippets can be previewed; they stay off until switched on.
---@param collection string?
---@param ft string?
function M.load(collection, ft)
  if collection and S.attached and S.held_back and S.held_back[collection] then
    local c = catalog().get(collection)
    if c then
      S.held_back[collection] = nil
      S.preview = S.preview or {}
      S.preview[collection] = true
      register(c)
    end
  end
  if not ft then return end
  local session = require("luasnip.session")
  if ft and not session.loaded_fts[ft] then
    -- Every loader LuaSnip's own load_lazy_loaded calls: a filetype marked
    -- loaded is skipped by LuaSnip afterwards.
    require("luasnip.loaders.from_lua")._load_lazy_loaded_ft(ft)
    require("luasnip.loaders.from_snipmate")._load_lazy_loaded_ft(ft)
    require("luasnip.loaders.from_vscode")._load_lazy_loaded_ft(ft)
    session.loaded_fts[ft] = true
  end
end

--- Every collection, as plain data (§14, §15.4): id, tier, label, loaded,
--- has_auto, only_auto (every loaded snippet of it an autosnippet), and in
--- the context (a window by default) whether it applies,
--- its state as actions judge it ("on", "off" or "mixed"), its reason, its
--- three-state value ("off", "on", "on+auto") and each filetype's.
---@param ctx? table `{ win = w }`, `{ ft = x }` or `{ F, E }`
---@return table[]
---@param opts? { counts?: boolean } `counts`: each row's `here`, how many of
--- its snippets apply in the context (loads the context's filetypes)
function M.collections(ctx, opts)
  ensure()
  local rows = require("snipdex.views").collections(state().context(ctx))
  if opts and opts.counts then
    local n = {}
    for _, r in ipairs(M.snippets(ctx or { win = 0 })) do
      if r.collection then n[r.collection] = (n[r.collection] or 0) + 1 end
    end
    for _, row in ipairs(rows) do row.here = n[row.id] or 0 end
  end
  return rows
end

--- One collection in detail, for a host's card (§15.4; :help
--- snipdex.summary()). Loads the context's filetypes, nothing else.
---@param id string
---@param ctx? table `{ win = w }` (default the current window) or `{ ft = x }`
---@param opts? { examples?: integer } examples per file (default 8)
---@return table? nil when no such collection
function M.summary(id, ctx, opts)
  ensure()
  ctx = ctx or { win = 0 }
  local rows = M.snippets(ctx, { collection = id })
  local row
  for _, c in ipairs(require("snipdex.views").collections(state().context(ctx))) do
    if c.id == id then row = c break end
  end
  return require("snipdex.views").summary(id, rows, row, opts)
end

--- Snippet files serving a filetype (§15.5): `{ path, file, collection,
--- tier, format, access, loaded, broken? }`, yours first.
---@param ft string
---@return table[]
function M.files(ft)
  ensure()
  local root = S.opts and S.opts.user_root
  if root == nil then root = vim.fn.stdpath("config") .. "/LuaSnip" end
  return require("snipdex.views").files(ft, root)
end

--- Your root's directory, or false (§6.4).
function M.user_root()
  ensure()
  local root = S.opts and S.opts.user_root
  if root == nil then root = vim.fn.stdpath("config") .. "/LuaSnip" end
  return root
end

--- Policy records by status (§9.6): orphaned, pending, ambiguous; each
--- with its line in the policy file.
function M.records()
  ensure()
  return require("snipdex.views").records()
end

--- Delete one record of yours (the collections view's orphaned group).
---@param rec table the record as `records()` returned it
---@return table `{ saved }` or `{ refused }`
function M.forget(rec)
  ensure()
  local cause = store().refusal()
  if cause then return { saved = false, refused = cause } end
  local r = {}
  for _, f in ipairs(require("snipdex.policy").FIELDS) do r[f] = rec[f] end
  local ok, err = store().write({ r }, {})
  return ok and { saved = true } or { saved = false, refused = "write_failed", detail = { msg = err } }
end

-- JSON lines (§7.5): scanned on demand, cached by mtime and size.
-- UPSTREAM: removed when the VS Code loader records each entry's line
-- (docs/upstream/01-multisnippet-source.md).
local line_cache = {}
local function json_line(path, name)
  local st = vim.uv.fs_stat(path)
  if not st then return nil end
  local stamp = st.mtime.sec .. "." .. st.mtime.nsec .. ":" .. st.size
  local hit = line_cache[path]
  if not hit or hit.stamp ~= stamp then
    local fd = io.open(path, "rb")
    local text = fd and fd:read("*a") or ""
    if fd then fd:close() end
    hit = { stamp = stamp, lines = require("snipdex.jsonc").key_lines(text) }
    line_cache[path] = hit
  end
  local l = hit.lines[name]
  return l and l[1] or nil
end

local function canon(id)
  local keys = vim.tbl_keys(id)
  table.sort(keys)
  local parts = {}
  for _, k in ipairs(keys) do parts[#parts + 1] = k .. "=" .. vim.inspect(id[k]) end
  return table.concat(parts, ";")
end

--- Snippets in a context, as plain data (§14): `{ win = w }`, or
--- `{ ft = x }` for F = {x}, E = redirect({x, "all"}). Loads E's filetypes
--- first. One row per identity: id (identity or unnamed cause),
--- collection, tier, fts, the applying ft, triggers, kind, name, desc,
--- source, snip_id, and its state, reason, shadowed_by, shadowed_aliases,
--- replaced_by, may_lose_to, pattern and copy (:help snipdex.snippets()).
---@param ctx { win?: integer, ft?: string }
---@param filter? { collection?: string, file?: string, ft?: string } `ft`: rows of that filetype only
---@return table[]
function M.snippets(ctx, filter)
  filter = filter or {}
  local _, E = context_fts(ctx)
  for _, ft in ipairs(E) do M.load(nil, ft) end
  local sctx = state().context(ctx)
  local order = {}
  for i, ft in ipairs(E) do order[ft] = i end
  -- One identity may be several entries (a file loaded for `all` and for
  -- markdown): merge them, then keep those applying in E.
  local merged, list = {}, {}
  local Eset = {}
  for _, ft in ipairs(E) do Eset[ft] = true end
  for _, e in ipairs(identity().entries(Eset)) do
    local id = e.id
    if (not filter.collection or id.collection == filter.collection) and (not filter.file or id.file == filter.file) then
      local key = id.unnamed and ("\0" .. tostring(e.group)) or canon(id)
      local m = merged[key]
      if not m then
        m = { id = id, entry = e, fts = {}, applying = nil, best = math.huge, kinds = {} }
        merged[key] = m
        list[#list + 1] = m
      end
      for _, k in ipairs(e.kinds) do m.kinds[k] = true end
      m.insts = m.insts or {}
      for _, inst in ipairs(e.instances) do
        local info = intake().info(inst)
        local fts = info and info.ftlist or {}
        -- One row per (identity, filetype) when a filetype is asked for: its
        -- instances filed under that filetype only.
        if not filter.ft or vim.tbl_contains(fts, filter.ft) then
          m.insts[#m.insts + 1] = inst
          for _, ft in ipairs(fts) do
            m.fts[ft] = true
            -- The applying filetype: the first registered filetype in E's order.
            if order[ft] and order[ft] < m.best then m.applying, m.best = ft, order[ft] end
          end
        end
      end
      if filter.ft and #m.insts > 0 then m.applying = filter.ft end
    end
  end
  local rows = {}
  for _, m in ipairs(list) do
    if m.applying and #m.insts > 0 then
      local id, e = m.id, m.entry
      e = setmetatable({ instances = m.insts }, { __index = e })
      local c = catalog().get(id.collection)
      local info = intake().info(e.instances[1]) or {}
      local source
      if id.file and c then
        local root = c.roots[info.fmt]
        local path = root and (root .. "/" .. id.file)
        local line = e.line
        if info.fmt == "vscode" and path and id.name then line = json_line(path, id.name) end
        source = { file = path, line = line }
      elseif id.path then
        source = { file = id.path, line = e.line }
      end
      local ftl = vim.tbl_keys(m.fts)
      table.sort(ftl)
      local kinds = vim.tbl_keys(m.kinds)
      local base = intake().base_of(m.insts[1])
      local dscr = rawget(base, "dscr")
      local row = { id = id, collection = id.collection, tier = c and c.tier or nil, fts = ftl,
        ft = m.applying, triggers = e.triggers, kind = (#kinds == 1 and kinds[1]) or "snippets",
        source = source, unnamed = id.unnamed, name = rawget(base, "name"),
        desc = type(dscr) == "table" and table.concat(dscr, " ") or (type(dscr) == "string" and dscr or nil),
        snip_id = rawget(m.insts[1], "id") }
      M._row_state(row, e, sctx)
      rows[#rows + 1] = row
    end
  end
  table.sort(rows, function(a, b)
    if a.triggers[1] ~= b.triggers[1] then return a.triggers[1] < b.triggers[1] end
    return canon(a.id) < canon(b.id)
  end)
  return rows
end

local function plain_record(r)
  if not r then return nil end
  local out = {}
  for _, f in ipairs(require("snipdex.policy").FIELDS) do out[f] = r[f] end
  out.layer = r.layer
  return out
end

-- The reason column (§5): who decided, at what level, for which filetype.
local function reason_of(res, kind)
  if res.held then return "held" end
  local w = res.w
  if not w then return nil end
  local who
  if w.layer == 3 then
    who = ({ "coll", "coll", "file", "you" })[w.level]
  else
    who = "default"
  end
  return w.ft and (who .. "\194\183" .. w.ft) or who
end

local function short(inst)
  local id = identity().of(inst)
  local b = intake().base_of(inst)
  return { id = id, trigger = rawget(b, "trigger"), collection = id and id.collection }
end

-- State, reason and notes of a row, from its kept instance (§5, §15.4).
function M._row_state(row, e, sctx)
  -- The row stands for the whole entry: its representative is an alias
  -- that is offered, else the first kept one. Aliases shadowed on their
  -- own are listed.
  local kept, res, partial
  for _, inst in ipairs(e.instances) do
    local r = state().result(inst, sctx)
    if r.applies and not r.suppressed then
      if r.state == "on" and not r.shadowed_by and not res then
        kept, res = inst, r
      elseif r.shadowed_by then
        partial = partial or {}
        partial[#partial + 1] = { trigger = rawget(intake().base_of(inst), "trigger"), by = short(r.shadowed_by) }
      end
    end
  end
  if not res then
    for _, inst in ipairs(e.instances) do
      local r = state().result(inst, sctx)
      if r.applies and not r.suppressed then kept, res = inst, r break end
      if r.applies and not res then kept, res = inst, r end
    end
    partial = nil
  end
  if not res then return end
  row.shadowed_aliases = partial
  local st = res.state
  if st == "on" then
    if res.replaced then st = "replaced"
    elseif res.shadowed_by then st = "shadowed"
    elseif rawget(kept, "hidden") == true then st = "hidden" end
  end
  row.state = st
  row.reason = row.unnamed and "unnamed" or reason_of(res)
  if res.replaced then row.replaced_by = short(res.replaced) end
  local info = intake().info(kept)
  if info and info.link then
    local cs = require("snipdex.copies").status(kept)
    row.copy = { status = cs.status, why = cs.why }
    local link = info.link
    if link and link.kind == "v1" then
      local o = {}
      for _, f in ipairs(require("snipdex.policy").FIELDS) do o[f] = link.rec[f] end
      o.state = nil
      row.copy.original = o
    end
    if cs.status ~= "ok" and cs.status ~= "none" then
      row.reason = row.reason and (row.reason .. ", " .. cs.status) or cs.status
    end
  end
  row.winner = plain_record(res.held and res.gate_w or res.w)
  row.held = res.held or nil
  if res.shadowed_by then row.shadowed_by = short(res.shadowed_by) end
  if res.may_lose_to then row.may_lose_to = short(res.may_lose_to) end
  row.pattern = not state().literal(intake().base_of(kept)) or nil
end

--- Switch selectors on or off (§9.3). Each item is `{ selector, ctx }`,
--- the context `{ win = w }`, `{ ft = x }` or `{ F, E }`; the file is
--- written once. Collections a change switches on start loading.
---@param items table[]
---@param want "on"|"off"
---@return table
function M.set(items, want)
  ensure()
  -- Each item is judged on what loads in its context, as its row was.
  for _, item in ipairs(items) do
    local ok, _, E = pcall(context_fts, item.ctx)
    for _, ft in ipairs(ok and E or {}) do M.load(nil, ft) end
  end
  local res = require("snipdex.actions").set(items, want)
  if S.attached then register_all() end
  return res
end

--- The one-time converter (§17): today's NoetherVim choices into the
--- policy file. `inputs = { toggles = path, disabled = list, tex = { conventions,
--- acronyms }, tex_collection?, config_dir? }`. Returns the report; on a
--- run that converted something, emits SnipdexNotice `converted`.
---@param inputs table
---@return table report
function M.migrate(inputs)
  ensure()
  -- Plugins installed since start are discovered and registered first, so
  -- their records can resolve (a record pending before converts now).
  catalog().discover_all()
  if S.attached then register_all() end
  local report = require("snipdex.migrate").run(inputs or {}, function(ft) M.load(nil, ft) end)
  if S.attached then register_all() end
  if report.written then
    store().notice("converted", tostring(#(report.converted or {})), { report = report })
  end
  return report
end

--- The wrapper copies use (§12.1): `replaces(link, snip_or_ms)`.
function M.replaces(link, snip) return require("snipdex.copies").replaces(link, snip) end

--- Copy an original into your root (§12.1), in the buffer, unsaved.
---@param id table the original's identity (a row's `id`)
---@param ctx { ft: string }|{ win: integer } the row's filetype, or a window
---@return table `{ path, line, buf }` or `{ refused = cause }`
function M.copy(id, ctx)
  ensure()
  local ft = ctx and ctx.ft
  if not ft then
    local sctx = state().context(ctx)
    local r = identity().resolve(id)
    local e = r.entries and r.entries[1]
    local res = e and state().result(e.instances[1], sctx)
    ft = res and res.ft or sctx.F[1]
  end
  return require("snipdex.copies").copy(id, ft)
end

--- The current original's text, for a diff (§12.3).
function M.original(id) return require("snipdex.copies").original(id) end

--- Restore an original: delete the copy's block in the buffer, unsaved.
function M.restore(copy_id) return require("snipdex.copies").restore(copy_id) end

--- Acknowledge a copy (record the original's current hash), or unlink an
--- orphaned one; in the buffer, unsaved.
function M.acknowledge(copy_id) return require("snipdex.copies").acknowledge(copy_id) end

--- Whether a LuaSnip snippet id is offered in a window: the host's
--- completion item filter (§11.1, G17).
---@param id integer
---@param win integer?
---@return boolean
function M.visible_id(id, win) return state().visible_id(id, win) end

--- `visible_id` for a list of ids, judged in one context (§11.1): what a
--- completion menu filter should call with all its items.
---@param ids integer[]
---@param win integer?
---@return boolean[]
function M.visible_ids(ids, win) return state().visible_ids(ids, win) end

--- Whether a snippet's trigger is a pattern, not literal text (E23).
---@param id integer
---@return boolean
function M.is_pattern(id)
  local ok, inst = pcall(require("luasnip").get_id_snippet, id)
  if not ok or not inst then return false end
  return not state().literal(intake().base_of(inst))
end

--- What health reports (§14, :help snipdex.audit()).
function M.audit()
  local unnamed = {}
  for _, e in ipairs(identity().entries()) do
    if e.id.unnamed then unnamed[e.id.unnamed] = (unnamed[e.id.unnamed] or 0) + 1 end
  end
  -- Runtime adds credited to you, with where they were made (§7.2, S50).
  local credited, seen_site = {}, {}
  intake().each(function(_, info)
    if info and info.runtime and info.collection == "@user" then
      local key = info.site or "?"
      if not seen_site[key] then
        seen_site[key] = true
        credited[#credited + 1] = { site = info.site }
      end
    end
  end)
  return require("snipdex.views").audit({
    collections = M.collections(),
    unnamed = unnamed,
    runtime_credited_to_user = credited,
    superseded = intake().superseded_count(),
    load_errors = intake().load_errors(),
    notes = catalog().notes(),
    checks = { store_source = intake().store_source(), hook = S.attached and not intake().stood_down(),
      guard = intake().guard(), stood_down = intake().stood_down(), wrapper_errors = state().errors() },
    held_back = vim.tbl_keys(S.held_back or {}),
    copies = (function()
      local ok, r = pcall(require("snipdex.copies").check)
      return ok and r or { error = tostring(r) }
    end)(),
    invalid_links = require("snipdex.copies").invalid_links(),
  })
end

return M
