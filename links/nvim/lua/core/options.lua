-- Editor options and defaults.
-- See `:help vim.opt`
-- For more options, you can see `:help option-list`

vim.opt.termguicolors = true

vim.g.mapleader = " "
vim.g.maplocalleader = " "
vim.g.snacks_animate = false

vim.opt.number = true
vim.opt.relativenumber = false
vim.opt.signcolumn = "yes"

-- Enable mouse mode, can be useful for resizing splits for example!
vim.opt.mouse = "a"

-- Don't show the mode, since it's already in the status line
vim.opt.showmode = false

-- Wrap lines by default.
-- NOTE: This is required; copilot's suggestions can be very long,
-- and they force the screen to jump around if wrap is disabled.
vim.opt.wrap = true
-- But never break a line mid-word
vim.opt.linebreak = true
-- And maintain a consistent level of indentation for wrapped lines
vim.opt.breakindent = true

-- When scrolling vertically, the cursor should reach the
-- top/bottom of the screen
vim.opt.scrolloff = 0
-- But it should never reach the right side of the screen;
-- that's reserved for the "extends" character
vim.opt.sidescrolloff = 1
-- And sideways scrolling should feel smooth
vim.opt.sidescroll = 1

-- Save undo history
vim.opt.undofile = true

-- The bridge works without DISPLAY. Keep tmux's terminal copies, but read
-- external changes from the desktop rather than tmux's last paste buffer.
local xclip = vim.fn.exepath("xclip")
if vim.g.clipboard == nil and xclip:match("/remote%-bridge%.d/shims/xclip$") then
  local copy = { xclip, "-i", "-selection", "clipboard" }
  if vim.env.TMUX and vim.fn.executable("tmux") == 1 then
    copy = { "tmux", "load-buffer", "-w", "-" }
  end
  local paste = { xclip, "-o", "-selection", "clipboard" }
  vim.g.clipboard = {
    name = "remote-bridge",
    copy = { ["+"] = copy, ["*"] = copy },
    paste = { ["+"] = paste, ["*"] = paste },
    cache_enabled = 0,
  }
end
vim.opt.clipboard = "unnamedplus"

-- Case-insensitive searching UNLESS \C or one or more capital letters in the search term
vim.opt.ignorecase = true
vim.opt.smartcase = true

-- Decrease update time
vim.opt.updatetime = 250

-- Decrease mapped sequence wait time
-- Displays which-key popup sooner
vim.opt.timeoutlen = 300
vim.opt.ttimeoutlen = 50

-- Configure how new splits should be opened
vim.opt.splitright = true
vim.opt.splitbelow = true
-- Keep splits anchored to the cursor for "split and go to definition" (-gd).
vim.opt.splitkeep = "cursor"

-- Sets how neovim will display certain whitespace characters in the editor.
--  See `:help 'list'` and `:help 'listchars'`
vim.opt.list = true
vim.opt.listchars = {
  tab = "| ",
  trail = "·",
  nbsp = "␣",
  precedes = "«",
  extends = "»",
}

-- Preview substitutions live, as you type!
vim.opt.inccommand = "split"

-- TODO: Most of these flags should just go into the global rg config file
vim.opt.grepprg = "rg --vimgrep --hidden -i -S"

-- Floating windows (e.g. which-key) should be slightly transparent
vim.opt.winblend = 0

-- Wrap text at 100 characters
vim.opt.textwidth = 100

vim.opt.laststatus = 3
-- Skip the SSH hostname and keep the built-in statusline from the filename onward.
local statusline = vim.go.statusline
local filename = statusline:find("%<%f", 1, true)
if filename and statusline:find("%#StatusLineRemote#", 1, true) then
  vim.go.statusline = statusline:sub(filename)
end

vim.opt.tabstop = 4
-- 0 makes each indent level one tabstop wide
vim.opt.shiftwidth = 0
vim.opt.expandtab = true

-- omg swap files are the worst
vim.opt.swapfile = false

vim.opt.conceallevel = 0

vim.opt.completeopt = { "menuone", "popup", "noinsert" }

-- floating windows should have a borderby default
vim.o.winborder = "rounded"

-- Treesitter-based folding
vim.opt.foldmethod = "expr"
vim.opt.foldexpr = "v:lua.vim.treesitter.foldexpr()"
vim.opt.foldlevelstart = 99 -- open all folds when opening a file
vim.opt.foldenable = true
vim.opt.foldtext = "" -- preserve syntax highlighting on the fold line
