-- Plugin specifications for vim.pack.add().
-- Keep the plugin list here; load config in lua/plugins/config/.

return {
  {
    src = "https://github.com/folke/tokyonight.nvim",
    name = "tokyonight",
  },
  {
    src = "https://github.com/folke/snacks.nvim",
    name = "snacks",
  },
  {
    src = "https://github.com/FylerOrg/fyler.nvim",
    name = "fyler",
  },
  {
    src = "https://github.com/nvim-mini/mini.icons",
    name = "mini.icons",
  },
  {
    src = "https://github.com/christoomey/vim-tmux-navigator",
    name = "vim-tmux-navigator",
  },
  {
    src = "https://github.com/folke/which-key.nvim",
    name = "which-key",
  },
  {
    src = "https://github.com/lewis6991/gitsigns.nvim",
    name = "gitsigns",
  },
  {
    src = "https://github.com/esmuellert/codediff.nvim",
    name = "codediff",
  },
  {
    src = "https://github.com/folke/flash.nvim",
    name = "flash",
  },
  {
    src = "https://github.com/stevearc/conform.nvim",
    name = "conform",
  },
  {
    src = "https://github.com/zbirenbaum/copilot.lua",
    name = "copilot",
  },
  {
    src = "https://github.com/saghen/blink.cmp",
    name = "blink.cmp",
    version = vim.version.range("1"),
  },
  {
    src = "https://github.com/tpope/vim-sleuth",
    name = "vim-sleuth",
  },
  {
    src = "https://github.com/neovim/nvim-lspconfig",
    name = "nvim-lspconfig",
  },
  {
    src = "https://github.com/nvim-treesitter/nvim-treesitter",
    name = "nvim-treesitter",
  },
  {
    src = "https://github.com/ian-howell/crease.nvim",
    name = "crease",
    version = "ianhowell/fix-fold-state",
  },
  {
    src = "https://github.com/ian-howell/ripple-on-save.nvim",
    name = "ripple-on-save",
  },
  {
    src = "https://github.com/ian-howell/ripple.nvim",
    name = "ripple",
  },
  {
    src = "https://github.com/nvim-mini/mini.surround",
    name = "mini.surround",
  },
  {
    src = "https://github.com/nvim-mini/mini.ai",
    name = "mini.ai",
  },
  {
    src = "https://github.com/nvim-treesitter/nvim-treesitter-textobjects",
    name = "nvim-treesitter-textobjects",
  },
  {
    src = "https://github.com/fatih/vim-go",
    name = "vim-go",
  },
  {
    src = "https://github.com/stevearc/quicker.nvim",
    name = "quicker",
  },
  {
    src = "https://github.com/nickjvandyke/opencode.nvim",
    name = "opencode.nvim",
    -- main supports OpenCode v2; tagged releases only support v1.
    version = "main",
  },
  {
    src = "https://github.com/MeanderingProgrammer/render-markdown.nvim",
    name = "render-markdown",
  },
  {
    src = "https://github.com/selimacerbas/live-server.nvim",
    name = "live-server.nvim",
  },
  {
    src = "https://github.com/selimacerbas/markdown-preview.nvim",
    name = "markdown-preview.nvim",
  },
}
