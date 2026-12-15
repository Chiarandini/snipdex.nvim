--- Small assertion helpers for snipdex's headless specs.
local H = { pass = 0, fail = 0 }

local function report(name, msg)
  H.fail = H.fail + 1
  io.stdout:write("FAIL: " .. name .. (msg and (" -- " .. msg) or "") .. "\n")
end

function H.ok(name, cond, msg)
  if cond then H.pass = H.pass + 1 else report(name, msg and tostring(msg)) end
end

function H.eq(name, got, want)
  if vim.deep_equal(got, want) then
    H.pass = H.pass + 1
  else
    report(name, ("got %s, want %s"):format(vim.inspect(got), vim.inspect(want)))
  end
end

--- A spike's finding, printed so the run doubles as the spike's record.
function H.note(fmt, ...)
  io.stdout:write("  note: " .. fmt:format(...) .. "\n")
end

--- Skip the rest of a spec when a dependency is missing.
function H.skip_unless(cond, why)
  if not cond then
    io.stdout:write("  skipped: " .. why .. "\n")
    os.exit(0)
  end
end

--- Run keys through the real mappings, as typed.
function H.feed(keys)
  vim.api.nvim_feedkeys(vim.keycode(keys), "tx", false)
end

function H.done()
  io.stdout:write(("  %d passed, %d failed\n"):format(H.pass, H.fail))
  os.exit(H.fail > 0 and 1 or 0)
end

return H
