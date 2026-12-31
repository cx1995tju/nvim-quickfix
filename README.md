# nvim-quickfix

在 Neovim 中用平铺窗口阅读原生 Quickfix 和 Location List。下方列表保留焦点，上方普通文件窗口负责预览和阅读。搜索、诊断和其他工具继续通过 Neovim 的原生 API 提供条目。

## 安装

要求 Neovim 0.11。使用 lazy.nvim 时可加入以下配置。

```lua
return {
  "git@github.com:cx1995tju/nvim-quickfix.git",
  main = "quickfix",
  lazy = false,
  opts = { height = 10, preview = true },
  keys = {
    { "<leader>wQ", function() require("quickfix").open() end, desc = "Open / return to list" },
  },
}
```

其他管理器可在启动时调用 `require("quickfix").setup({})`，并自行绑定返回键。插件设置全局 `quickfixtextfunc` 和下方四个跳转键。建议关闭接管同一窗口的插件。

## 阅读

1. 用 `:copen` 打开 Quickfix，或在拥有 Location List 的窗口执行 `:lopen`。也可以从 Telescope 把结果发到 Quickfix。
2. 移动光标预览，按 Enter 在同一个窗口阅读。窗口显示真实 buffer，沿用文件类型、折叠和编辑插件。切换文件时通过 `:hide buffer` 保留未保存修改。
3. 在阅读窗口用 `]q` 和 `[q` 切换条目。按上例配置的 `<leader>wQ` 返回列表，支持跨 Tab。普通文件内移动光标不会跟随更改列表索引。
4. 用 `s` 选择条目，按 `zn` 将选中项保存到新的原生列表，按 Ctrl+o 回到原列表。

Quickfix 全局共享，Location List 归属原文件窗口。关闭列表后，返回键可以重新打开它。若 Location List 的所属窗口也已关闭，插件会提示。没有关联列表时返回键打开当前 Tab 的 Quickfix。用 `Ctrl+w T` 把列表移到独立 Tab 时，首次预览会在上方创建阅读窗口。默认列表位于底部，沿用原生打开高度，可通过 `height` 设置，最多占屏幕高度的 45%。显式指定 `width` 时仍使用左侧布局。

使用 `:tab split` 放大列表时，副本默认暂停自动预览。用 `j/k` 浏览、选择和切换列表历史都会保留单窗口。按 Enter 可主动打开文件。关闭放大的 Tab 回到原列表，沿用原来的预览开关并跟随当前条目。

## 快捷键

在列表按 `gh` 打开英文速查，按 `Esc`、`q` 或 `gh` 回到原位置。标题显示当前选择、预览和历史状态。列表接收 Search 等工具的结果，后续按以下范围操作。

| 分类 | 作用范围 |
| --- | --- |
| Selection | `s` 和 `S` 调整选择。选中后，`zn` 或 `zN` 按选择创建新的原生列表，原列表保留在历史中 |
| Actions | `y` 和 `a` 使用选中项，无选择时使用全部条目 |
| Open & Preview | 只读取光标所在条目 |
| Navigation | 在条目和文件组之间移动，方括号跳转键也可在阅读窗口使用 |
| History & Return | `Ctrl+o/i` 切换列表历史。返回键从文件回到列表，沿用原来的选择和位置 |

放大和返回快捷键由个人配置提供，速查仅在配置了 `<leader>wz` 或 `<leader>wQ` 时显示对应按键。

| 按键 | 行为 |
| --- | --- |
| `]q` / `[q` | 下一条 / 上一条 |
| `]Q` / `[Q` | 下一组 / 上一组的首条 |
| `J` / `K` | 下一组 / 上一组 |
| `za` / `zM` / `zR` | 切换当前组 / 全部折叠 / 全部展开 |
| Enter / `x` / `v` / `t` | 阅读 / 水平分屏 / 垂直分屏 / 新 Tab |
| `p` / Ctrl+n / Ctrl+p | 开关自动预览 / 向下或向上滚动预览 |
| Ctrl+o / Ctrl+i | 较旧 / 较新的原生列表 |
| `H` | 用 Telescope 模糊查找列表历史 |
| `s` / `S` | 切换当前选择并下移 / 全选或清空 |
| `zn` / `zN` | 保留 / 排除选中项，创建新列表 |
| `y` / `a` | 复制 / 准备 AI 上下文，未选择时使用全部 |
| `q` | 关闭列表 |

连续出现的同一文件条目构成一组，保留原始顺序。每组先显示匹配数量，再显示灰色目录和青色文件名。正文只显示行号，去掉行首缩进，保留表格和代码内部空白。跳转、复制和 AI 上下文仍使用原始列号与文本。每条结果对应一行。按 `zM` 后每组只占一行，多条组显示数量和路径，单条组追加行号和正文。空间不足时单条组缩写目录，按 `za` 展开查看原路径。

列表保留原生 `/` 和 `?` 搜索高亮。Winbar 显示查询词，插件不会自动给正文中的查询词上色。可用 `QuickfixPath`、`QuickfixMeta` 和 `QuickfixSelected` 自定义路径、辅助信息和选择标记的颜色。

选择按列表 ID 保存在内存中，切换历史会恢复。保留和排除要求至少选中一项，并避免生成空列表。

## 可选依赖

- `H` 使用 telescope.nvim。Ctrl+o 和 Ctrl+i 直接使用原生历史。
- `y` 使用系统剪贴板。复制格式为 `path:line:column:text`，缺少的字段会省略。
- `a` 默认通过 gp.nvim 的 `:GpChatNew vsplit` 预填上下文，等待用户输入。内容包括工作目录、列表标题、历史位置、选择数量、文件位置、类型和条目文本。聊天插件可能在本地保存草稿。

可在 `opts.ai` 中设置 `agent` 为 `"gp"`、`"clipboard"`、`"codex"` 或回调函数。Codex 模式复制上下文，在当前目录启动终端并等待手动粘贴。回调接收包含 `text`、`root`、`source`、`title`、`id`、`nr`、`selected`、`matches`、`results` 的表。默认上限为 `max_results = 100`、`max_bytes = 32768`，超过时提示缩小选择。

## 测试

在仓库根目录执行。测试使用内存 buffer、仓库内的 Lua 文件和 AI 回调，无需安装其他插件。

```sh
nvim --headless -u NONE -i NONE -n -l tests/session.lua
```
