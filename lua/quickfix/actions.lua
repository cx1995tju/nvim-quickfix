local M = {}
local list = require("quickfix.list")
local function lines(m)
  local text = {}
  for _, e in ipairs(list.subset(m, false)) do
    local name = list.path(e)
    if e.lnum > 0 then name = name .. ":" .. e.lnum end
    if e.col > 0 then name = name .. ":" .. e.col end
    local detail = (e.type ~= "" and "[" .. e.type .. "] " or "") .. e.text
    text[#text + 1] = (name .. (detail ~= "" and ":" .. detail or "")):gsub("[\r\n]+", " ↵ ")
  end
  return text
end

local function copy(rows)
  if vim.fn.has("clipboard") == 1 and vim.fn.setreg("+", rows, "v") == 0 then return true end
  vim.notify("无法写入系统剪贴板", vim.log.levels.WARN)
end

function M.copy(m)
  local rows = lines(m)
  if #rows > 0 and copy(rows) then vim.notify(("已复制 %d 条结果"):format(#rows)) end
end

function M.ai(q, opts)
  local m, agent = q.model, opts.agent or "gp"
  local n = vim.tbl_count(m.selected)
  local count = n > 0 and n or #m.items
  if count == 0 then return end
  local limit = "上下文超过限制，请用 s 选择更少的条目"
  if count > (opts.max_results or 100) then return vim.notify(limit) end
  local ctx = {
    root = vim.fn.getcwd(), source = m.name, title = m.title, id = m.id, nr = m.nr, selected = n,
    matches = #m.items, results = lines(m),
  }
  local out = { "# " .. m.name, "- Root: " .. vim.json.encode(ctx.root), "- Title: " .. vim.json.encode(m.title),
    ("- List: %d/%d · %d entries · %d selected"):format(m.nr, m.total, #m.items, n), "", "## Results", "" }
  for _, row in ipairs(ctx.results) do table.insert(out, "    " .. row) end
  ctx.text = table.concat(out, "\n")
  if #ctx.text > (opts.max_bytes or 32768) then return vim.notify(limit) end
  if type(agent) == "function" then return agent(ctx) end
  if agent == "clipboard" then return copy(out) end
  if agent == "codex" then
    if vim.fn.executable("codex") == 0 then return vim.notify("未找到 codex") end
    if not copy(out) then return end
    vim.cmd("botright vnew")
    if vim.fn.jobstart({ "codex" }, { term = true, cwd = ctx.root }) <= 0 then
      vim.cmd("close")
      return vim.notify("Codex 启动失败，上下文已复制")
    end
    vim.cmd("startinsert")
    return vim.notify("上下文已复制，请手动粘贴")
  end
  if agent ~= "gp" then return vim.notify("Unknown AI agent") end
  if vim.fn.exists(":GpChatNew") ~= 2 then pcall(require, "gp") end
  if vim.fn.exists(":GpChatNew") ~= 2 then return vim.notify("未找到 gp.nvim") end
  local api = vim.api
  vim.cmd("GpChatNew vsplit")
  local b = api.nvim_get_current_buf()
  if b == q.buf then return vim.notify("未能创建对话") end
  vim.list_extend(out, { "", "" })
  api.nvim_buf_set_lines(b, -1, -1, false, out)
  api.nvim_win_set_cursor(0, { api.nvim_buf_line_count(b), 0 })
  vim.schedule(function() if api.nvim_get_current_buf() == b then vim.cmd("startinsert!") end end)
end
return M
