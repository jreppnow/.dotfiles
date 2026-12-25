-- Only what the plugin needs, so that the tests do not depend on the surrounding config.
local packages = vim.fs.joinpath(vim.fn.stdpath("data"), "site/pack/core/opt")
vim.opt.runtimepath:append({
  vim.fs.joinpath(packages, "plenary.nvim"),
  vim.fs.joinpath(packages, "telescope.nvim"),
  vim.fs.joinpath(packages, "nvim-rooter.lua"),
  vim.fn.getcwd(),
})
vim.opt.swapfile = false
vim.cmd.runtime("plugin/plenary.vim")
