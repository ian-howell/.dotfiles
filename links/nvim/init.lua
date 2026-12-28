vim.loader.enable()

-- An optional private overlay can add plugin/ and lua/ files on top of this config.
local overlay = vim.fn.expand("~/.config/work/nvim")
if vim.uv.fs_stat(overlay) then
  vim.opt.runtimepath:append(overlay)
end

require("core")
require("plugins")
require("review").setup()
