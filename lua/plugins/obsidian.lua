return {
  "obsidian-nvim/obsidian.nvim",
  version = "*",
  cmd = "Obsidian",
  ft = "markdown",
  dependencies = { "nvim-lua/plenary.nvim" },
  ---@module 'obsidian'
  ---@type obsidian.config
  opts = {
    legacy_commands = false,
    workspaces = {
      {
        name = "notes",
        path = "~/Documents/notes",
      },
    },
    picker = {
      name = "telescope.nvim",
    },
  },
}
