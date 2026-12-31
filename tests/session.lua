-- From the repository root: nvim --headless -u NONE -i NONE -n -l tests/session.lua
local api, fn = vim.api, vim.fn
vim.opt.runtimepath:prepend(fn.getcwd())
vim.cmd("syntax enable")
local context
local reader = require("quickfix")
reader.setup({ ai = { agent = function(ctx) context = ctx end } })

local function settle()
  vim.wait(20)
  assert(vim.v.errmsg == "", vim.v.errmsg)
end
local function press(key)
  local map = fn.maparg(key, "n", false, true)
  assert(map.callback, "Missing mapping " .. key)
  map.callback()
  settle()
  api.nvim_exec_autocmds("CursorMoved", {})
end

local w, b = api.nvim_get_current_win(), api.nvim_get_current_buf()
vim.o.hlsearch = true
fn.setreg("/", "中文")
vim.v.hlsearch = 1
local other = api.nvim_create_buf(true, false)
api.nvim_buf_set_lines(b, 0, -1, false, { "first", "second", "last" })
api.nvim_buf_set_lines(other, 0, -1, false, { "second file" })
local items = {
  { bufnr = b, lnum = 1, col = 3, text = "  \t中文 first | FIRST" },
  { bufnr = b, lnum = 2, text = "second" },
  { bufnr = other, lnum = 1, text = "warning", type = "W", user_data = { code = 42 } },
  { bufnr = b, lnum = 3, text = "last" },
}
fn.setqflist({}, " ", { items = items, title = "Content · Grep (first)", context = { test = 42 } })
vim.cmd("copen")
settle()
local q = api.nvim_get_current_win()
local function check_bottom()
  local tree = fn.winlayout()
  assert(tree[1] == "col" and tree[2][#tree[2]][2] == api.nvim_get_current_win())
end
check_bottom()
assert(fn.line("$") == 4 and fn.getline(1) == "    1  中文 first | FIRST")
assert(vim.wo.foldcolumn == "0" and vim.bo.syntax == "OFF")
assert(vim.wo.winbar:find("Grep · first") and not vim.wo.winbar:find("Content"))
assert(fn.getqflist({ title = 0 }).title == "Content · Grep (first)")
assert(fn.getqflist()[1].col == 3 and api.nvim_win_get_cursor(w)[2] == 2)
local function check_search()
  assert(vim.v.hlsearch == 1 and fn.getreg("/") == "中文")
  local hl = vim.opt_local.winhighlight:get()
  assert(not hl.Search and not hl.CurSearch)
  local ns = api.nvim_get_namespaces()["quickfix.groups"]
  for _, mark in ipairs(api.nvim_buf_get_extmarks(0, ns, { 0, 0 }, { 0, -1 }, { details = true })) do
    assert(not mark[4].hl_group or mark[4].hl_group == "QuickfixMeta")
  end
end
check_search()
assert(fn.winsaveview().topfill == 1)
local function check_folds()
  vim.cmd("normal! zM")
  assert(fn.foldclosedend(1) == 2)
  assert(not fn.foldtextresult(1):find("first"))
  for _, row in ipairs({ 3, 4 }) do
    assert(fn.foldclosed(row) == row and fn.foldclosedend(row) == row)
    local label = fn.foldtextresult(row)
    assert(label:find(":1  W warning", 1, true) or label:find(":3  last", 1, true))
  end
  vim.cmd("redraw!")
  vim.cmd("normal! zR")
  assert(fn.foldclosed(1) == -1 and fn.foldclosed(3) == -1)
end
check_folds()
api.nvim_exec_autocmds("SafeState", { buffer = 0 })
assert(fn.winsaveview().topfill == 1)
press("p")
press("J")
assert(fn.line(".") == 3 and api.nvim_win_get_buf(w) == b)
press("p")
assert(api.nvim_win_get_buf(w) == other and vim.bo[b].modified)
press("s")
press("a")
assert(context.selected == 1 and context.results[1]:find("warning") and context.matches == 4)
press("zn")
assert(#fn.getqflist() == 1 and fn.getqflist()[1].user_data.code == 42)
vim.cmd("normal! zM")
assert(fn.foldclosed(1) == 1 and fn.foldtextresult(1):find("warning"))
vim.cmd("normal! zR")
assert(fn.getqflist({ context = 0 }).context.test == 42)
press("<C-o>")
assert(#fn.getqflist() == 4 and vim.wo.winbar:find("1 selected"))
press("<C-i>")
assert(#fn.getqflist() == 1)
press("<C-o>")
press("S")
press("a")
assert(context.selected == 4)
press("S")
press("a")
assert(context.selected == 0 and #context.results == 4)
local function check_help(scope, count, action, preview, close)
  local win, pos = api.nvim_get_current_win(), fn.line(".")
  press("gh")
  assert(api.nvim_win_get_config(0).relative == "editor")
  local text = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  for _, label in ipairs({ "Selection", count, "Keep → new list", "Actions", action,
    "Open & Preview", preview, "Navigation", "History & Return", scope }) do
    assert(text:find(label, 1, true), label)
  end
  press(close)
  assert(api.nvim_get_current_win() == win and fn.line(".") == pos)
end
check_help("Global · List 1/2", "0 of 4 selected", "All entries", "Preview on", "q")
press("K")
press("t")
assert(fn.tabpagenr("$") == 2 and api.nvim_get_current_buf() == other)
press("]q")
assert(api.nvim_get_current_buf() == b and fn.line(".") == 3)
reader.open()
settle()
assert(api.nvim_get_current_win() == q and fn.line(".") == 4)
press("q")

api.nvim_set_current_win(w)
fn.setloclist(w, {}, " ", { items = items, title = "Content · Grep (first)" })
vim.cmd("lopen")
settle()
local loc = api.nvim_get_current_win()
check_bottom()
check_search()
check_folds()
assert(vim.wo.winbar:find("Location List"))
assert(fn.getline(1) == "    1  中文 first | FIRST" and vim.wo.foldcolumn == "0")
press("s")
press("p")
check_help("This window · List 1/1", "1 of 4 selected", "Selected entries only", "Preview off", "<Esc>")
press("p")
press("zN")
assert(#fn.getloclist(w) == 3 and #fn.getqflist() == 4)
press("<C-o>")
assert(#fn.getloclist(w) == 4 and vim.wo.winbar:find("1 selected"))
press("t")
press("]q")
reader.open()
settle()
assert(api.nvim_get_current_win() == loc and fn.line(".") == 3)
assert(fn.getqflist({ idx = 0 }).idx == 4)
press("q")
reader.open()
settle()
assert(vim.wo.winbar:find("Location List") and fn.line(".") == 3)
press("q")
vim.cmd("copen")
settle()
vim.cmd("wincmd T")
settle()
assert(fn.winnr("$") == 1)
press("[q")
assert(fn.winnr("$") == 2 and vim.bo.buftype == "quickfix")
check_bottom()
press("q")

-- A zoom (tab split) shares the list and must not recreate the preview on j/k.
for _, loc in ipairs({ false, true }) do
  local owner = api.nvim_get_current_win()
  if loc then
    fn.setloclist(owner, items, " ")
    vim.cmd("lopen")
  else
    fn.setqflist(items, " ")
    vim.cmd("copen")
  end
  settle()
  local original = api.nvim_get_current_win()
  local global = fn.getqflist({ id = 0, idx = 0 })
  vim.cmd("tab split")
  settle()
  assert(vim.wo.winbar:find(loc and "Location List" or "Quickfix"))
  check_help(loc and "This window" or "Global", "0 of 4 selected", "All entries", "Preview off", "gh")
  for _, k in ipairs({ "j", "k", "j" }) do
    vim.cmd("normal! " .. k)
    api.nvim_exec_autocmds("CursorMoved", {})
    settle()
    assert(fn.winnr("$") == 1 and vim.bo.buftype == "quickfix")
  end
  press("s")
  press("zn")
  assert(fn.line("$") == 1 and fn.getline(1):find("second"))
  press("<C-o>")
  assert(fn.line(".") == 3 and fn.winnr("$") == 1)
  if loc then assert(vim.deep_equal(global, fn.getqflist({ id = 0, idx = 0 }))) end
  local copy = fn.tabpagenr()
  api.nvim_set_current_win(original)
  vim.cmd(copy .. "tabclose")
  settle()
  assert(api.nvim_get_current_win() == original and fn.line(".") == 3)
  assert(api.nvim_win_get_buf(owner) == other)
  press("q")
end

-- A fresh file first seen via j/k must run normal filetype detection before reading.
vim.cmd("filetype on")
for _, case in ipairs({
  { loc = false, file = "lua/quickfix/view.lua", read = "<CR>" },
  { loc = true, file = "lua/quickfix/list.lua", read = "t" },
}) do
  local owner = api.nvim_get_current_win()
  local target = fn.bufadd(fn.fnamemodify(case.file, ":p"))
  assert(not api.nvim_buf_is_loaded(target))
  local detected = false
  api.nvim_create_autocmd("FileType", {
    buffer = target, once = true, callback = function(ev) detected = ev.match == "lua" end,
  })
  local rows = { { bufnr = b, lnum = 1 }, { bufnr = target, lnum = 2 } }
  if case.loc then
    fn.setloclist(owner, rows, " ")
    vim.cmd("lopen")
  else
    fn.setqflist(rows, " ")
    vim.cmd("copen")
  end
  settle()
  vim.cmd("normal! j")
  api.nvim_exec_autocmds("CursorMoved", {})
  settle()
  assert(api.nvim_win_get_buf(owner) == target and vim.bo.buftype == "quickfix")
  assert(detected and vim.bo[target].filetype == "lua", "preview skipped FileType")
  press(case.read)
  assert(api.nvim_get_current_buf() == target and vim.bo.filetype == "lua")
  reader.open()
  settle()
  press("q")
end
print("Quickfix and Location List session passed")
