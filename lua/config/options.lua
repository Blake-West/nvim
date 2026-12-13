

vim.opt.number = true
vim.opt.relativenumber = true

vim.opt.tabstop = 2
vim.opt.shiftwidth = 2
vim.opt.expandtab = true
vim.opt.autoindent = true
vim.opt.smartindent = true

vim.g.loaded_netrw = 1
vim.g.loaded_netrwPlugin = 1
vim.opt.termguicolors = true

vim.opt.scrolloff = 5

vim.opt.autoread = true

-- obsidian.nvim's UI features (checkbox icons, concealed link syntax) need this
vim.api.nvim_create_autocmd("FileType", {
  pattern = "markdown",
  callback = function()
    vim.opt_local.conceallevel = 2
  end,
})

-- Auto-reload files changed outside of Neovim
vim.api.nvim_create_autocmd({ "FocusGained", "BufEnter", "CursorHold" }, {
  command = "checktime",
})

-- Root Neovim's cwd at the path passed on the command line so pickers,
-- nvim-tree, etc. operate there instead of the shell's launch dir. Only the
-- nvim process is affected; the shell returns to its own dir on exit.
vim.api.nvim_create_autocmd("VimEnter", {
  callback = function()
    local arg = vim.fn.argv(0)
    if arg == nil or arg == "" then
      return
    end
    local target = vim.fn.isdirectory(arg) == 1 and arg or vim.fn.fnamemodify(arg, ":h")
    if vim.fn.isdirectory(target) == 1 then
      vim.cmd.cd(vim.fn.fnameescape(target))
    end
  end,
})
