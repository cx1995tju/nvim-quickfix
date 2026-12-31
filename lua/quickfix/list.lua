-- The native stack owns lists, history and the active index. Only marks are private.
local M = {}
local api, fn = vim.api, vim.fn
local marks, stacks = {}, {}

function M.visible(q)
  return q.win and api.nvim_win_is_valid(q.win) and api.nvim_win_get_buf(q.win) == q.buf
end

local function owner(q)
  if q.source and M.visible(q.source) then return q.source.win end
  if M.visible(q) then return q.win end
  if q.owner and q.owner ~= 0 and api.nvim_win_is_valid(q.owner) then return q.owner end
end

function M.get(q, what)
  if not q.loc then return fn.getqflist(what) end
  local w = owner(q)
  if w then return fn.getloclist(w, what) end
  return {}
end

local function set(q, action, what)
  if not q.loc then return fn.setqflist({}, action, what) == 0 end
  local w = owner(q)
  if not w then return false end
  if q.source and action == " " then
    return api.nvim_win_call(w, function() return fn.setloclist(0, {}, action, what) == 0 end)
  end
  return fn.setloclist(w, {}, action, what) == 0
end

function M.position(q, idx)
  local now = M.get(q, { id = 0, idx = 0 })
  if now.id ~= q.model.id then return false end
  return now.idx == idx or set(q, "a", { id = now.id, idx = idx })
end

function M.path(item)
  local b = item.bufnr
  if b and b > 0 and api.nvim_buf_is_valid(b) then
    local name = api.nvim_buf_get_name(b)
    if name ~= "" then return fn.fnamemodify(name, ":~:.") end
    return "[Buffer " .. b .. "]"
  end
  return item.module ~= "" and item.module or "[No file]"
end

function M.reload(q)
  local m = M.get(q, { id = 0, items = 0, idx = 0, nr = 0, title = 0, context = 0 })
  if not m.items then return end
  m.total = M.get(q, { nr = "$" }).nr
  m.name = q.loc and "Location List" or "Quickfix"
  m.groups, m.rows = {}, {}
  local group
  for i, item in ipairs(m.items) do
    local key = item.bufnr > 0 and item.bufnr or item.module
    if not group or group.key ~= key then
      group = { first = i, key = key, path = M.path(item), nr = #m.groups + 1 }
      table.insert(m.groups, group)
    end
    group.last, m.rows[i] = i, group
  end
  -- Preserve marks across history visits, but not across replaced entries.
  for id in pairs(marks) do
    local owner = stacks[id]
    local exists = owner == 0 and fn.getqflist({ id = id })
      or (api.nvim_win_is_valid(owner) and fn.getloclist(owner, { id = id }))
    if not exists or exists.id ~= id then marks[id], stacks[id] = nil, nil end
  end
  m.selected = marks[m.id] or {}
  if m.id > 0 then marks[m.id], stacks[m.id] = m.selected, q.owner or 0 end
  for i, old in pairs(m.selected) do
    if not vim.deep_equal(m.items[i], old) then m.selected[i] = nil end
  end
  q.model = m
  q.tick = M.visible(q) and api.nvim_buf_get_changedtick(q.buf)
  return m
end

function M.mark(m, i)
  if not m.items[i] then return end
  if m.selected[i] then m.selected[i] = nil else m.selected[i] = m.items[i] end
end

function M.all(m)
  local clear = vim.tbl_count(m.selected) == #m.items
  for i, item in ipairs(m.items) do m.selected[i] = not clear and item or nil end
end

function M.subset(m, exclude)
  local rows = {}
  local all = not next(m.selected)
  for i, item in ipairs(m.items) do
    if all or (m.selected[i] ~= nil) ~= exclude then rows[#rows + 1] = item end
  end
  return rows
end

function M.filter(q, exclude)
  local m = q.model
  if not next(m.selected) then return vim.notify("Select entries first") end
  local items = M.subset(m, exclude)
  if #items == 0 then return vim.notify("No entries would remain") end
  local title = (exclude and "Exclude · " or "Keep · ") .. m.title
  return set(q, " ", { nr = "$", title = title, items = items, context = m.context })
end

function M.history(q, nr)
  local total = M.get(q, { nr = "$" }).nr
  if not total or nr < 1 or nr > total then return end
  api.nvim_win_call(q.loc and owner(q) or q.win, function()
    vim.cmd(("silent %d%shistory"):format(nr, q.loc and "l" or "c"))
  end)
end

function M.pick(q)
  local entries = {}
  for n = q.model.total, 1, -1 do
    local row = M.get(q, { nr = n, title = 0, size = 0, id = 0 })
    local text = ("%s %2d  %s  [%d]"):format(n == q.model.nr and ">" or " ", n, row.title, row.size)
    entries[#entries + 1] = { value = row.id, display = text, ordinal = text }
  end
  if not pcall(require, "telescope") then return vim.notify("History picker requires telescope.nvim") end
  local actions, state = require("telescope.actions"), require("telescope.actions.state")
  require("telescope.pickers").new({}, {
    prompt_title = q.model.name .. " History",
    finder = require("telescope.finders").new_table({ results = entries, entry_maker = function(e) return e end }),
    sorter = require("telescope.config").values.generic_sorter({}),
    attach_mappings = function(buf)
      actions.select_default:replace(function()
        local entry = state.get_selected_entry()
        actions.close(buf)
        if not entry or not M.visible(q) then return end
        local row = M.get(q, { id = entry.value, nr = 0 })
        if row.nr then M.history(q, row.nr) end
      end)
      return true
    end,
  }):find()
end

return M
