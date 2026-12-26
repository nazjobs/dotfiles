local function patch_module(plugin_dir, name, original, replacement)
  local module = "codex." .. name
  if package.loaded[module] then
    return
  end

  local path = plugin_dir .. "/lua/codex/" .. name .. ".lua"
  local source = table.concat(vim.fn.readfile(path), "\n")
  local first, last = source:find(original, 1, true)
  if not first then
    return
  end
  local patched = source:sub(1, first - 1) .. replacement .. source:sub(last + 1)
  package.loaded[module] = assert(loadstring(patched, "@" .. path))()
end

local function load_codex_modules(plugin_dir)
  -- Newer Codex builds omit the cursor-style escape the plugin expects.
  local legacy = "  return not state.startup_draft and output:find(composer_cursor_pattern) ~= nil"
  local readiness = [[
  local status, frame = output:match(".*\27%]7501;state=(%a+):app=codex[^\27]*\27\\(.*)")
  -- An idle agent can still have a menu open. Wait for the composer to render.
  local composer = status == "idle" and frame:find("Ask Codex to do anything.-\27%[%?25h") ~= nil
  return not state.startup_draft and (composer or output:find(composer_cursor_pattern) ~= nil)]]
  patch_module(plugin_dir, "terminal", legacy, readiness)

  -- A new draft belongs to its source project, even if another project's panel is running.
  patch_module(
    plugin_dir,
    "ask",
    "  local cwd = status.cwd or status.resolved_cwd",
    [[  local cwd = opts.follow_up and status.cwd
    or require("codex.cwd").resolve(bufnr, config.cwd, config.root_markers)]]
  )
end

return {
  "nwiizo/codex.nvim",
  cond = not vim.g.vscode,
  event = "VeryLazy",
  opts = {},
  config = function(plugin, opts)
    load_codex_modules(plugin.dir)
    require("codex").setup(opts)
    require("config.codex_accounts").setup(require("codex.terminal"))

    local group = vim.api.nvim_create_augroup("DotfilesCodex", { clear = true })
    local switch_keys = { "<C-w>w", "<C-Tab>" }
    vim.api.nvim_create_autocmd("User", {
      group = group,
      pattern = "CodexStarted",
      callback = function(event)
        local buf = event.data.bufnr
        for _, key in ipairs(switch_keys) do
          vim.keymap.set("t", key, "<C-\\><C-n><C-w>w", { buf = buf, desc = "Go to next window" })
        end
        vim.keymap.set("t", "<C-w>q", "<C-\\><C-n><Cmd>CodexStop<CR>", { buf = buf, desc = "Stop Codex" })
        vim.keymap.set("t", "<C-w>a", "<C-\\><C-n><Cmd>CodexAccount<CR>", { buf = buf, desc = "Choose Codex account" })
      end,
    })
    vim.api.nvim_create_autocmd("BufWinEnter", {
      group = group,
      pattern = "codex://ask",
      callback = function(event)
        for _, key in ipairs(switch_keys) do
          vim.keymap.set({ "n", "i" }, key, require("codex.ask").hide, {
            buf = event.buf,
            desc = "Return to editor and keep Codex draft",
          })
        end
      end,
    })
    vim.api.nvim_create_autocmd("VimLeavePre", {
      group = group,
      callback = function()
        local terminal = package.loaded["codex.terminal"]
        if terminal then
          local status = terminal.status()
          if status.running and terminal.stop() then
            vim.fn.jobwait({ status.jobid }, 1000)
          end
        end
      end,
    })
  end,
  keys = {
    { "<leader>a", "", desc = "+ai", mode = { "n", "x" } },
    { "<leader>ac", "<cmd>Codex<cr>", desc = "Toggle Codex" },
    { "<leader>aA", "<cmd>CodexAccount<cr>", desc = "Choose Codex account" },
    { "<leader>ap", "<cmd>CodexPrompt<cr>", desc = "Prompt Codex" },
    { "<leader>af", "<cmd>CodexFocus<cr>", desc = "Focus or hide Codex" },
    { "<leader>ar", "<cmd>CodexResume<cr>", desc = "Resume Codex" },
    { "<leader>aC", "<cmd>CodexContinue<cr>", desc = "Continue latest Codex session" },
    { "<leader>ab", "<cmd>CodexAdd<cr>", desc = "Add current buffer to Codex" },
    { "<leader>aa", "<cmd>CodexAsk<cr>", desc = "Ask Codex with file context" },
    { "<leader>as", ":<C-U>CodexSendVisual<cr>", mode = "x", desc = "Send selection to Codex" },
    { "<leader>aS", ":<C-U>CodexAddVisual<cr>", mode = "x", desc = "Add selection to Codex composer" },
    {
      "<leader>as",
      "<cmd>CodexTreeAdd<cr>",
      desc = "Add explorer files to Codex",
      ft = { "NvimTree", "neo-tree", "oil", "minifiles", "netrw", "snacks_picker_list" },
    },
    { "<leader>ad", "<cmd>CodexDiff<cr>", desc = "View tracked changes" },
    { "<leader>aq", "<cmd>CodexStop<cr>", desc = "Stop Codex" },
  },
}
