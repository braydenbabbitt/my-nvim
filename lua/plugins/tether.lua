-- tether.nvim - Neovim UI for the tether agent workflow
-- Installed from a local checkout (not yet published); `dir` points lazy at the repo.

return {
  "braydenbabbitt/tether.nvim",
  dir = vim.fn.expand("~/projects/tether.nvim"),
  cmd = "Tether",
  opts = {
    agent = { cmd = { "claude" } },
  },
  keys = {
    { "<leader>aTp", "<cmd>Tether plans<cr>", desc = "Plans" },
    { "<leader>aTm", "<cmd>Tether markers<cr>", desc = "Markers" },
    { "<leader>aTs", "<cmd>Tether start<cr>", desc = "Start plan" },
    { "<leader>aTt", "<cmd>Tether toggle<cr>", desc = "Toggle agent" },
  },
}
