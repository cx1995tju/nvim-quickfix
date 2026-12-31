local M = {}
local api, fn = vim.api, vim.fn
local ns = api.nvim_create_namespace("quickfix.groups")
local signs = api.nvim_create_namespace("quickfix.selection")
local models = {}

function M.colors()
  local function color(name, opts)
    opts.default = true
    api.nvim_set_hl(0, name, opts)
  end
  local dark = vim.o.background == "dark"
  color("QuickfixPath", { fg = dark and "#70cbd3" or "#006775", ctermfg = 6, bold = true })
  color("QuickfixMeta", { fg = dark and "#929292" or "#676767", ctermfg = 8 })
  color("QuickfixSelected", { fg = dark and "#98c379" or "#307432", ctermfg = 2 })
end

local function prefix(e)
  local pos = e.lnum > 0 and tostring(e.lnum) or "-"
  local kind = e.type ~= "" and e.type .. " " or ""
  return ("%5s  "):format(pos), kind
end

local function body(item)
  return (item.text:gsub("^%s+", ""):gsub("[\r\n]+", " ↵ "))
end

local function heading(g, arrow, compact)
  local dir, name = g.path:match("^(.*/)([^/]+)$")
  dir, name = dir or "", name or g.path
  if compact and dir ~= "" then
    -- Reserve room for the match in narrow windows. Keep the filename intact.
    local budget = api.nvim_win_get_width(0) - 38 - fn.strdisplaywidth(name)
    if fn.strdisplaywidth(dir) > budget then
      dir = fn.pathshorten(dir)
      if fn.strdisplaywidth(dir) > budget then dir = "…/" end
    end
  end
  return {
    { ("%s %3d  "):format(arrow, g.last - g.first + 1), "QuickfixMeta" },
    { dir, "QuickfixMeta" },
    { name, "QuickfixPath" },
  }
end

-- Keep the native title intact for history, copies and AI context.
local function search_title(title)
  local scope, mode, query = title:match("^(.-)Content · (.-) %((.+)%)$")
  if mode then return scope .. mode .. " · " .. query end
  return title
end

function M.format(info)
  local what = { id = info.id, items = 0 }
  local data = info.quickfix == 1 and fn.getqflist(what) or fn.getloclist(info.winid, what)
  local out = {}
  for i = info.start_idx, info.end_idx do
    if not data.items or not data.items[i] then return {} end
    local item = data.items[i]
    local pos, kind = prefix(item)
    out[#out + 1] = pos .. kind .. body(item)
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
  if not g then return fn.foldtext() end
  if g.first ~= g.last then return heading(g, "▸") end
  local item = m.items[g.first]
  local chunks = heading(g, "·", true)
  local pos, kind = prefix(item)
  chunks[#chunks + 1] = { ":" .. vim.trim(pos) .. "  ", "QuickfixMeta" }
  chunks[#chunks + 1] = { kind .. body(item), "Normal" }
  return chunks
end

function M.bar(q)
  local m = q.model
  local title = ("%s [%d/%d]  %s"):format(m.name, m.nr, m.total, search_title(m.title))
  local n = vim.tbl_count(m.selected)
  local state = (q.preview and "" or "  Preview off") .. (n > 0 and ("  %d selected"):format(n) or "")
  vim.wo[q.win][0].winbar = title:gsub("%%", "%%%%"):gsub("[\r\n]", " ") .. "%=" .. state .. "  %l/%L"
end

function M.mark(q, i)
  local b = q.buf
  local start = i and i - 1 or 0
  api.nvim_buf_clear_namespace(b, signs, start, i or -1)
  for row in pairs(q.model.selected) do
    if not i or row == i then
      api.nvim_buf_set_extmark(b, signs, row - 1, 0, { sign_text = "●", sign_hl_group = "QuickfixSelected" })
    end
  end
  M.bar(q)
end

function M.show_heading()
  local m = models[api.nvim_get_current_buf()]
  if not m or not m.rows[1] then return end
  local state = fn.winsaveview()
  if state.topline == 1 and state.topfill == 0 and fn.foldclosed(1) < 0 then
    fn.winrestview({ topfill = 1 })
  end
end

function M.draw(q)
  local m, b = q.model, q.buf
  models[b] = m
  -- The built-in qf syntax treats everything before the first pipe as a path.
  -- Here paths live on virtual lines, and pipes may be part of the result.
  vim.bo[b].syntax = "OFF"
  local wo = vim.wo[q.win][0]
  wo.number, wo.relativenumber, wo.wrap, wo.cursorline = false, false, false, true
  wo.signcolumn, wo.foldcolumn, wo.foldminlines = "yes:1", "0", 0
  vim.opt_local.fillchars:append({ fold = " " })
  vim.opt_local.winhighlight:append({ QuickFixLine = "CursorLine", Folded = "Normal" })
  wo.foldtext = "v:lua.QuickfixView.foldtext()"
  wo.foldexpr = "v:lua.QuickfixView.fold(v:lnum)"
  wo.foldmethod, wo.foldlevel, wo.foldenable = "expr", 1, true
  api.nvim_buf_clear_namespace(b, ns, 0, -1)
  for _, g in ipairs(m.groups) do
    api.nvim_buf_set_extmark(b, ns, g.first - 1, 0, {
      virt_lines_above = true, virt_lines = { heading(g, "▾") },
    })
  end
  for i, e in ipairs(m.items) do
    local pos, kind = prefix(e)
    local offset = #pos
    api.nvim_buf_add_highlight(b, ns, "QuickfixMeta", i - 1, 0, offset)
    if kind ~= "" then
      local hl = ({ E = "DiagnosticError", W = "DiagnosticWarn", I = "DiagnosticInfo" })[e.type] or "DiagnosticHint"
      api.nvim_buf_add_highlight(b, ns, hl, i - 1, offset, offset + #kind)
    end
  end
  M.mark(q)
  -- Neovim otherwise hides virtual lines above the first visible entry.
  M.show_heading()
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
    "  za           Toggle group        zM / zR   Fold / open groups",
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
