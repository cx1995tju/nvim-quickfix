local M = {}
local api, fn = vim.api, vim.fn

-- These bindings are supplied by the user's config, not by this plugin.
local function leader_key(suffix)
  local leader = vim.g.mapleader or "\\"
  if not next(fn.maparg(leader .. suffix, "n", false, true)) then return end
  return (leader == " " and "Space " or fn.keytrans(leader)) .. suffix
end

local function contents(q, width)
  local lines, marks = {}, {}
  local function put(text, group)
    local offset = #lines[#lines]
    lines[#lines] = lines[#lines] .. text
    if group then marks[#marks + 1] = { group, #lines - 1, offset, offset + #text } end
  end
  local function section(name, note)
    if #lines > 0 and width >= 68 then lines[#lines + 1] = "" end
    lines[#lines + 1] = " "
    put(name, "Title")
    if fn.strdisplaywidth(lines[#lines] .. "  " .. note) > width then
      lines[#lines + 1] = ""
    end
    put("  " .. note, "Comment")
  end
  local function binding(key, label)
    put(key, "Special")
    put(string.rep(" ", math.max(1, 12 - fn.strdisplaywidth(key))) .. label)
  end
  local function row(key, label, key2, label2)
    lines[#lines + 1] = "  "
    binding(key, label)
    if not key2 then return end
    local pad = 37 - fn.strdisplaywidth(lines[#lines])
    if width < 68 or pad < 2 then return row(key2, label2) end
    put(string.rep(" ", pad))
    binding(key2, label2)
  end

  local m = q.model
  local selected = vim.tbl_count(m.selected)
  local count = ("%d of %d selected"):format(selected, #m.items)
  section("Selection", count .. (selected == 0 and " · Select before zn / zN" or ""))
  row("s", "Toggle selection", "S", "Select / clear all")
  row("zn", "Keep → new list", "zN", "Exclude → new list")

  section("Actions", selected > 0 and "Selected entries only" or "All entries (no selection)")
  row("y", "Copy entries", "a", "Prepare AI context")

  section("Open & Preview", "Current entry · Preview " .. (q.preview and "on" or "off"))
  row("Enter", "Read", "t", "New tab")
  row("x", "Horizontal split", "v", "Vertical split")
  row("p", "Toggle preview", "Ctrl+n/p", "Scroll down / up")

  section("Navigation", "Bracket keys also work while reading")
  row("]q / [q", "Next / prev entry", "]Q / [Q", "Next / prev group")
  row("J / K", "Next / prev group", leader_key("wz"), "Zoom / restore")
  row("za", "Toggle group", "zM / zR", "Fold / open all")

  section("History & Return", ("%s · List %d/%d"):format(q.loc and "This window" or "Global", m.nr, m.total))
  row("Ctrl+o/i", "Back / forward", "H", "Find history")
  local back = leader_key("wQ")
  if back then row(back, "Return from file", "q", "Close list") else row("q", "Close list") end
  return lines, marks
end

function M.open(q)
  local width = math.min(70, math.max(1, vim.o.columns - 4))
  local lines, marks = contents(q, width)
  local rows = 0
  for _, line in ipairs(lines) do
    rows = rows + math.max(1, math.ceil(fn.strdisplaywidth(line) / width))
  end
  local height = math.min(rows, math.max(1, vim.o.lines - 4))
  local b = api.nvim_create_buf(false, true)
  vim.bo[b].bufhidden = "wipe"
  api.nvim_buf_set_lines(b, 0, -1, false, lines)
  vim.bo[b].modifiable = false
  for _, mark in ipairs(marks) do api.nvim_buf_add_highlight(b, -1, unpack(mark)) end
  local w = api.nvim_open_win(b, true, {
    relative = "editor", style = "minimal", border = "rounded", width = width, height = height,
    row = math.max(0, math.floor((vim.o.lines - height - 3) / 2)),
    col = math.max(0, math.floor((vim.o.columns - width - 2) / 2)),
    title = " " .. q.model.name .. " Help ", footer = " Esc / q / gh  Back ", footer_pos = "right",
  })
  vim.wo[w].wrap = true
  for _, key in ipairs({ "q", "<Esc>", "gh" }) do
    vim.keymap.set("n", key, function()
      api.nvim_win_close(w, true)
      if api.nvim_win_is_valid(q.win) then api.nvim_set_current_win(q.win) end
    end, { buffer = b })
  end
end

return M
