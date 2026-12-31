local api, fn = vim.api, vim.fn
local list, view = require("quickfix.list"), require("quickfix.view")
local M = {}
local windows, readers = {}, {}
local config

local function is_file(w)
  if not w or w == 0 or not api.nvim_win_is_valid(w) or api.nvim_win_get_config(w).relative ~= "" then return false end
  local bo = vim.bo[api.nvim_win_get_buf(w)]
  return bo.buftype == "" and not vim.wo[w].winfixbuf and (bo.bufhidden == "" or bo.bufhidden == "hide")
end

local function current()
  local w = api.nvim_get_current_win()
  local q = windows[w]
  if not q or not list.visible(q) then return end
  if not q.model or q.tick ~= api.nvim_buf_get_changedtick(q.buf) then
    if list.reload(q) then view.draw(q) end
  end
  if q.model then return q end
end

local function link(q, w)
  q.read = w
  readers[w] = q
end

local function bottom_height(q, height)
  local limit = math.max(1, math.floor(vim.o.lines * 0.45))
  api.nvim_win_set_height(q.win, math.min(config.height or height, limit))
  vim.wo[q.win].winfixheight = true
end

local function layout(q)
  if #api.nvim_tabpage_list_wins(q.tab) < 2 then return end
  if config.width then
    vim.wo[q.win].winfixheight = false
    vim.cmd("wincmd H")
    api.nvim_win_set_width(q.win, math.min(config.width, math.floor(vim.o.columns * 0.45)))
    return
  end
  local tree = fn.winlayout()
  local height = api.nvim_win_get_height(q.win)
  if tree[1] ~= "col" or tree[2][#tree[2]][2] ~= q.win then
    vim.cmd("wincmd J")
  end
  bottom_height(q, height)
end

local function split(q, how)
  local base = is_file(q.read) and api.nvim_win_get_tabpage(q.read) == q.tab and q.read or q.win
  local w
  api.nvim_win_call(base, function()
    if how == "t" then vim.cmd("tabnew")
    elseif how == "preview" and not config.width then vim.cmd("aboveleft new")
    elseif how == "x" then vim.cmd("belowright new")
    else vim.cmd("belowright vnew") end
    w = api.nvim_get_current_win()
  end)
  if how == "preview" and not config.width then
    bottom_height(q, 10)
  end
  return w
end

local function show(q, i, how, target)
  local item = q.model.items[i]
  if not item or item.bufnr <= 0 or not api.nvim_buf_is_valid(item.bufnr) then return end
  local b = item.bufnr
  if not api.nvim_buf_is_loaded(b) and fn.filereadable(api.nvim_buf_get_name(b)) == 0 then return end
  local w = target or q.read
  if how == "t" or how == "v" or how == "x" then
    w = split(q, how)
  elseif not is_file(w) or (not target and api.nvim_win_get_tabpage(w) ~= q.tab) then
    if not list.visible(q) then return end
    w = split(q, "preview")
    link(q, w)
  end
  readers[w] = q
  api.nvim_win_call(w, function()
    if api.nvim_get_current_buf() ~= b then
      -- :hide leaves modified buffers intact even with 'nohidden' and 'autowrite'.
      vim.cmd("silent keepalt hide buffer " .. b)
    end
    local line = math.min(math.max(1, item.lnum), api.nvim_buf_line_count(b))
    if item.lnum == 0 and item.pattern ~= "" then
      local ok, pos = pcall(fn.search, item.pattern, "nw")
      if ok and pos > 0 then line = pos end
    end
    local col = math.max(1, item.col)
    if item.vcol == 1 then col = math.max(1, fn.virtcol2col(w, line, col)) end
    api.nvim_win_set_cursor(w, { line, col - 1 })
    vim.cmd("normal! zvzz")
  end)
  if how and not target then api.nvim_set_current_win(w) end
end

local function sync(q, i, preview)
  if not q.model.items[i] or not list.position(q, i) then return end
  if list.visible(q) then
    if api.nvim_win_get_cursor(q.win)[1] ~= i then api.nvim_win_set_cursor(q.win, { i, 0 }) end
    if i == 1 and api.nvim_get_current_win() == q.win then view.show_heading() end
    q.row = i
  end
  if preview and q.preview then show(q, i) end
end

local function move(delta, groups)
  local w = api.nvim_get_current_win()
  local here = current()
  local q = here or readers[w]
  if not q then
    -- Outside a reading session retain native jumps, including their counts.
    local cmd = groups and (delta > 0 and "cnfile" or "cpfile") or (delta > 0 and "cnext" or "cprevious")
    return vim.cmd(tostring(vim.v.count1) .. cmd)
  end
  local m = q.model
  if not here then
    if not is_file(w) then return end
    if not list.visible(q) or q.tick ~= api.nvim_buf_get_changedtick(q.buf) then m = list.reload(q) end
    if not m then return end
  end
  local i = here and fn.line(".") or list.get(q, { idx = 0 }).idx
  if not m.rows[i] then return end
  if groups then
    local g = m.groups[m.rows[i].nr + delta * vim.v.count1]
    if not g then return end
    i = g.first
  else
    i = i + delta * vim.v.count1
  end
  if not m.items[i] then return end
  sync(q, i, here ~= nil)
  if not here then show(q, i, nil, w) end
end

function M.open()
  local w = api.nvim_get_current_win()
  local q = readers[w]
  if current() then return end
  if q and list.visible(q) then
    api.nvim_set_current_win(q.win)
    return
  end
  if q and q.loc then
    if not q.owner or q.owner == 0 or not api.nvim_win_is_valid(q.owner) then return vim.notify("Location List owner closed") end
    api.nvim_set_current_win(q.owner)
    vim.cmd(config.width and "topleft vertical lopen" or "botright lopen")
  else
    local win = fn.getqflist({ winid = 0 }).winid
    if win and win > 0 then return api.nvim_set_current_win(win) end
    vim.cmd(config.width and "topleft vertical copen" or "botright copen")
  end
end

local function maps(b)
  -- Reopening the first fold can hide its virtual heading without moving the cursor.
  api.nvim_clear_autocmds({ group = "QuickfixReader", event = "SafeState", buffer = b })
  api.nvim_create_autocmd("SafeState", {
    group = "QuickfixReader", buffer = b,
    callback = function() if fn.line(".") == 1 then view.show_heading() end end,
  })
  local function map(keys, desc, action)
    vim.keymap.set("n", keys, function()
      local q = current()
      if q then action(q, fn.line(".")) end
    end, { buffer = b, nowait = true, desc = desc })
  end
  for k, desc in pairs({ ["<CR>"] = "Read", x = "Split", v = "Vertical split", t = "New tab" }) do
    map(k, desc, function(q, i) sync(q, i); show(q, i, k) end)
  end
  map("p", "Toggle preview", function(q, i)
    q.preview = not q.preview
    view.bar(q)
    if q.preview then show(q, i) end
  end)
  for key, delta in pairs({ ["<C-n>"] = 1, ["<C-p>"] = -1 }) do
    map(key, "Scroll preview", function(q)
      if is_file(q.read) then
        api.nvim_win_call(q.read, function()
          vim.cmd("normal! " .. vim.keycode(delta > 0 and "<C-d>" or "<C-u>"))
        end)
      end
    end)
  end
  map("s", "Toggle selection", function(q, i)
    list.mark(q.model, i)
    view.mark(q, i)
    if i < #q.model.items then vim.cmd("normal! j") end
  end)
  map("S", "Select / clear all", function(q) list.all(q.model); view.mark(q) end)
  map("zn", "Keep selected", function(q) list.filter(q, false) end)
  map("zN", "Exclude selected", function(q) list.filter(q, true) end)
  map("J", "Next group", function() move(1, true) end)
  map("K", "Previous group", function() move(-1, true) end)
  for key, delta in pairs({ ["<C-o>"] = -1, ["<C-i>"] = 1 }) do
    map(key, "List history", function(q) list.history(q, q.model.nr + delta * vim.v.count1) end)
  end
  map("H", "Find history", list.pick)
  map("y", "Copy entries", function(q) require("quickfix.actions").copy(q.model) end)
  map("a", "Prepare AI context", function(q) require("quickfix.actions").ai(q, config.ai or {}) end)
  map("gh", "Quick reference", function(q) require("quickfix.help").open(q) end)
  map("q", "Close list", function(q)
    local target = q.read or q.owner
    if #api.nvim_list_wins() == 1 then return vim.cmd("enew") end
    api.nvim_win_close(q.win, false)
    if is_file(target) and api.nvim_win_get_tabpage(target) == q.tab then
      api.nvim_set_current_win(target)
    end
  end)
end

-- :tab split keeps the original list open, unlike CTRL-W T which moves it.
local function zoom_source(q)
  if #api.nvim_tabpage_list_wins(q.tab) ~= 1 then return end
  local prev = fn.tabpagenr("#")
  if prev == 0 then return end
  local src = windows[fn.win_getid(fn.tabpagewinnr(prev), prev)]
  if src and src.buf == q.buf and src.tab ~= q.tab and list.visible(src) then return src end
end

local function attach(w)
  if not api.nvim_win_is_valid(w) then return end
  local b = api.nvim_win_get_buf(w)
  if vim.bo[b].buftype ~= "quickfix" then return end
  local q = windows[w]
  if not q or q.buf ~= b then
    local loc = fn.getwininfo(w)[1].loclist == 1
    local owner = loc and fn.getloclist(w, { filewinid = 0 }).filewinid or nil
    local prev = fn.win_getid(fn.winnr("#"))
    q = { win = w, buf = b, loc = loc, owner = owner, tab = api.nvim_win_get_tabpage(w), preview = config.preview ~= false }
    windows[w] = q
    local target = loc and owner or prev
    if is_file(target) and api.nvim_win_get_tabpage(target) == q.tab then link(q, target) end
    maps(b)
  end
  if q.pending then return end
  q.pending = true
  vim.schedule(function()
    q.pending = false
    if not list.visible(q) then return end
    local focused = api.nvim_get_current_win() == w
    api.nvim_win_call(w, function()
      if not q.layout then
        q.layout = true
        local src = zoom_source(q)
        if src then
          -- A tab copy of a location list reports itself as a global quickfix window.
          q.source, q.loc, q.owner = src, src.loc, src.owner
          q.preview, q.read = false, nil
          q.model, q.tick = src.model, src.tick
        else
          layout(q)
        end
      end
      local changed = q.tick ~= api.nvim_buf_get_changedtick(b)
      if changed then
        if not list.reload(q) then return end
        view.draw(q)
      else
        view.bar(q)
      end
      local i = list.get(q, { idx = 0 }).idx
      local refresh = changed or q.resume
      q.resume = nil
      if i and i > 0 then sync(q, i, refresh and focused and is_file(q.read)) end
    end)
  end)
end

function M.setup(opts)
  config = opts or {}
  _G.QuickfixView = view
  vim.o.quickfixtextfunc = "v:lua.QuickfixView.format"
  local group = api.nvim_create_augroup("QuickfixReader", { clear = true })
  view.colors()
  api.nvim_create_autocmd("ColorScheme", { group = group, callback = view.colors })
  api.nvim_create_autocmd({ "BufWinEnter", "WinEnter" }, {
    group = group, callback = function(ev)
      if vim.bo.buftype ~= "quickfix" then return end
      local w = api.nvim_get_current_win()
      attach(w)
      -- Native history refreshes the source window, not its tab copy.
      if ev.event == "BufWinEnter" then
        for copy, q in pairs(windows) do
          if q.source and q.source.win == w then attach(copy) end
        end
      end
    end,
  })
  api.nvim_create_autocmd("CursorMoved", {
    -- Preview loads real files here. Allow BufReadPost and FileType to run.
    group = group, nested = true, callback = function(ev)
      if vim.bo[ev.buf].buftype ~= "quickfix" then return end
      local q = current()
      local i = fn.line(".")
      if q and not q.pending and i ~= q.row then sync(q, i, true) end
    end,
  })
  api.nvim_create_autocmd("WinClosed", {
    group = group, callback = function(ev)
      local w = tonumber(ev.match)
      local q = windows[w]
      if q and q.source then q.source.resume = true end
      windows[w], readers[w] = nil, nil
    end,
  })
  api.nvim_create_autocmd("BufWipeout", { group = group, callback = function(ev) view.forget(ev.buf) end })
  for key, delta in pairs({ ["]q"] = 1, ["[q"] = -1, ["]Q"] = 1, ["[Q"] = -1 }) do
    local groups = key:sub(2) == "Q"
    vim.keymap.set("n", key, function() move(delta, groups) end,
      { desc = (delta > 0 and "Next " or "Previous ") .. (groups and "file group" or "entry") })
  end
end

return M
