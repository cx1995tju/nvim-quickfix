local M = {}
local api, fn = vim.api, vim.fn
local ns = api.nvim_create_namespace("quickfix.groups")
local signs = api.nvim_create_namespace("quickfix.selection")
local models = {}

local function line(e)
  local pos = e.lnum > 0 and tostring(e.lnum) or "-"
  if e.col > 0 then pos = pos .. ":" .. e.col end
  local kind = e.type ~= "" and e.type .. " " or ""
  return ("%7s  %s%s"):format(pos, kind, e.text:gsub("[\r\n]+", " ↵ ")), pos, kind
end

function M.format(info)
  local what = { id = info.id, items = 0 }
  local data = info.quickfix == 1 and fn.getqflist(what) or fn.getloclist(info.winid, what)
  local out = {}
  for i = info.start_idx, info.end_idx do
    if not data.items or not data.items[i] then return {} end
    out[#out + 1] = line(data.items[i])
  end
  return out
end

function M.fold(i)
  local m = models[api.nvim_get_current_buf()]
  local g = m and m.rows[i]
  if not g then return 0 end
  return g.first == i and ">1" or 1
end

function M.foldtext()
  local m = models[api.nvim_get_current_buf()]
  local g = m and m.rows[vim.v.foldstart]
  if g then return ("▸ %s  [%d]"):format(g.path, g.last - g.first + 1) end
  return fn.foldtext()
end

function M.bar(q)
  local m = q.model
  local title = ("%s [%d/%d]  %s"):format(m.name, m.nr, m.total, m.title)
  local n = vim.tbl_count(m.selected)
  local state = (q.preview and "" or "  Preview off") .. (n > 0 and ("  %d selected"):format(n) or "")
  vim.wo[q.win][0].winbar = title:gsub("%%", "%%%%"):gsub("[\r\n]", " ") .. "%=" .. state .. "  [%l/%L]"
end

function M.mark(q, i)
  local b = q.buf
  local start = i and i - 1 or 0
  api.nvim_buf_clear_namespace(b, signs, start, i or -1)
  for row in pairs(q.model.selected) do
    if not i or row == i then
      api.nvim_buf_set_extmark(b, signs, row - 1, 0, { sign_text = "●", sign_hl_group = "DiagnosticInfo" })
    end
  end
  M.bar(q)
end

function M.draw(q)
  local m, b = q.model, q.buf
  models[b] = m
  local wo = vim.wo[q.win][0]
  wo.number, wo.relativenumber, wo.wrap, wo.cursorline = false, false, false, true
  wo.signcolumn, wo.foldcolumn, wo.foldminlines = "yes:1", "1", 0
  wo.foldtext = "v:lua.QuickfixView.foldtext()"
  wo.foldexpr = "v:lua.QuickfixView.fold(v:lnum)"
  wo.foldmethod, wo.foldlevel, wo.foldenable = "expr", 1, true
  api.nvim_buf_clear_namespace(b, ns, 0, -1)
  for _, g in ipairs(m.groups) do
    api.nvim_buf_set_extmark(b, ns, g.first - 1, 0, {
      virt_lines_above = true, virt_lines_leftcol = true,
      virt_lines = { { { " ▾ " .. g.path, "Directory" }, { "  [" .. (g.last - g.first + 1) .. "]", "Comment" } } },
    })
  end
  local query = m.title:match("^Content.- %((.+)%)$")
  for i, e in ipairs(m.items) do
    local text, pos, kind = line(e)
    local offset = math.max(7, #pos) + 2
    api.nvim_buf_add_highlight(b, ns, "LineNr", i - 1, 0, offset)
    if kind ~= "" then
      local hl = ({ E = "DiagnosticError", W = "DiagnosticWarn", I = "DiagnosticInfo" })[e.type] or "DiagnosticHint"
      api.nvim_buf_add_highlight(b, ns, hl, i - 1, offset, offset + #kind)
    end
    if query then
      local from, to = text:lower():find(query:lower(), offset + #kind + 1, true)
      if from then api.nvim_buf_add_highlight(b, ns, "Search", i - 1, from - 1, to) end
    end
  end
  M.mark(q)
  -- Neovim otherwise hides virtual lines above the first visible entry.
  if m.rows[1] and fn.line("w0") == 1 then fn.winrestview({ topfill = 1 }) end
end

function M.forget(b) models[b] = nil end

function M.help(q)
  local lines = {
    " Actions   Selected items or all entries",
    "  s            Toggle selection    S         Select / clear all",
    "  zn           Keep selected       zN        Exclude selected",
    "  y            Copy entries        a         Prepare AI context",
    "",
    " Open & Preview   Current entry",
    "  Enter        Read                t         New tab",
    "  x            Horizontal split    v         Vertical split",
    "  p            Toggle preview      Ctrl+n/p  Scroll down / up",
    "",
    " Navigation",
    "  ]q / [q      Next / previous entry",
    "  ]Q / [Q      Next / previous file group (also J / K)",
    "  Ctrl+o/i     Older / newer list  H         Find history",
    "  <leader>wQ   Return to list      q         Close list",
    "  za           Toggle group        zM / zR   Fold / open all",
  }
  local width = math.min(66, vim.o.columns - 4)
  local height = 0
  local b = api.nvim_create_buf(false, true)
  vim.bo[b].bufhidden = "wipe"
  api.nvim_buf_set_lines(b, 0, -1, false, lines)
  vim.bo[b].modifiable = false
  for i, text in ipairs(lines) do
    height = height + math.max(1, math.ceil(#text / width))
    if text:match("^ %S") then api.nvim_buf_add_highlight(b, -1, "Title", i - 1, 0, -1) end
  end
  height = math.min(height, vim.o.lines - 4)
  local w = api.nvim_open_win(b, true, {
    relative = "editor", style = "minimal", border = "rounded", width = width, height = height,
    row = math.floor((vim.o.lines - height - 3) / 2), col = math.floor((vim.o.columns - width - 2) / 2),
    title = " " .. q.model.name .. " Help ", footer = " Esc / q / gh  Back ", footer_pos = "right",
  })
  vim.wo[w].wrap = true
  for _, k in ipairs({ "q", "<Esc>", "gh" }) do
    vim.keymap.set("n", k, function()
      api.nvim_win_close(w, true)
      if api.nvim_win_is_valid(q.win) then api.nvim_set_current_win(q.win) end
    end, { buffer = b })
  end
end
return M
