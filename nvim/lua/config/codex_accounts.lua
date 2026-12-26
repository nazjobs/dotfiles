local M = {}

local default_account = 4
local fish_functions = vim.fs.joinpath(vim.env.XDG_CONFIG_HOME or vim.fn.expand("~/.config"), "fish/functions")
local launcher = {
  "fish",
  "--no-config",
  "-c",
  "set -p fish_function_path $argv[1]; set -g __codex_profile_exec 1; $argv[2] $argv[3..-1]",
  fish_functions,
}

local function command(account)
  return vim.list_extend(vim.deepcopy(launcher), { "codex" .. account })
end

local function account_of(status)
  local wrapper = status.argv and status.argv[#launcher + 1]
  return wrapper and tonumber(wrapper:match("^codex(%d+)$"))
end

local function notify(message)
  vim.notify(message, vim.log.levels.WARN, { title = "Codex accounts" })
end

local function list_accounts()
  local accounts = {}
  if vim.uv.fs_stat(fish_functions) then
    for name in vim.fs.dir(fish_functions) do
      local account = name:match("^codex([1-9]%d*)%.fish$")
      if account then
        accounts[#accounts + 1] = tonumber(account)
      end
    end
  end
  table.sort(accounts, function(a, b)
    if (a == default_account) ~= (b == default_account) then
      return a == default_account
    end
    return a < b
  end)
  return accounts
end

function M.setup(terminal)
  local config = require("codex.config").get()
  local codex = require("codex")
  local open, send, focus = terminal.open, terminal.send, terminal.focus
  local choosing = false

  -- The thread picker uses a separate stdio app-server. Interactive sessions are
  -- launched below through the same account wrappers as the Fish commands.
  config.cmd = command(default_account)
  config.app_server.cmd = vim.list_extend(command(default_account), { "app-server" })

  local function choose(cwd, action, cancelled)
    if choosing then
      notify("Finish choosing an account first")
      return false
    end
    local status = terminal.status()
    local origin = vim.api.nvim_get_current_win()
    if not cwd and status.bufnr == vim.api.nvim_get_current_buf() then
      cwd = status.cwd
    end
    if not cwd then
      local err
      cwd, err = require("codex.cwd").resolve(0, config.cwd, config.root_markers)
      if not cwd then
        notify(err)
        return false
      end
    end
    local accounts = list_accounts()
    if #accounts == 0 then
      notify("No codexN Fish account wrappers found")
      return false
    end
    choosing = true
    vim.ui.select(accounts, {
      prompt = "Codex account",
      format_item = function(account)
        local label = "C" .. account
        if account == default_account then
          label = label .. " (default)"
        end
        if status.running and account == account_of(status) then
          label = label .. " (running)"
        end
        return label
      end,
      snacks = { sort = { fields = { "score:desc", "idx" } } },
    }, function(account)
      local function finish()
        choosing = false
        if not account then
          if cancelled then
            cancelled(false)
          end
          return
        end
        if vim.api.nvim_win_is_valid(origin) then
          vim.api.nvim_set_current_win(origin)
        end
        config.cmd = command(account)
        config.app_server.cmd = vim.list_extend(command(account), { "app-server" })
        if not action(cwd) and cancelled then
          cancelled(false)
        end
      end

      local running = terminal.status()
      if account and running.running and (account ~= account_of(running) or cwd ~= running.cwd) then
        codex.stop()
        vim.fn.jobwait({ running.jobid }, 2000)
        if terminal.is_running() then
          notify("The running Codex session could not stop")
          account = nil
        end
        -- Let the old terminal's exit callback restore its editor window first.
        vim.schedule(finish)
      else
        finish()
      end
    end)
    return true
  end

  terminal.open = function(opts)
    opts = opts or {}
    return choose(opts.cwd, function(cwd)
      return open(vim.tbl_extend("force", opts, { cwd = cwd }))
    end)
  end

  terminal.send = function(text, opts)
    opts = opts or {}
    return choose(opts.cwd, function(cwd)
      return send(text, vim.tbl_extend("force", opts, { cwd = cwd }))
    end, opts.on_complete)
  end

  terminal.toggle = function(opts)
    if terminal.is_visible() then
      return terminal.hide()
    end
    return terminal.open(opts)
  end

  terminal.focus = function()
    if terminal.is_visible() then
      return focus()
    end
    return terminal.open()
  end

  -- The Fish wrapper resolves the latest session by ID across all four logins.
  codex.continue = function()
    return terminal.open()
  end

  local input_hint = terminal._input_hint
  terminal._input_hint = function()
    local hint = input_hint()
    local account = vim.b.codex_account
    return account and hint ~= "" and ("C" .. account .. " · " .. hint) or hint
  end
  vim.api.nvim_create_autocmd("User", {
    group = vim.api.nvim_create_augroup("DotfilesCodexAccounts", { clear = true }),
    pattern = "CodexStarted",
    callback = function(event)
      vim.b[event.data.bufnr].codex_account = account_of(event.data)
    end,
  })
  vim.api.nvim_create_user_command("CodexAccount", function()
    terminal.open()
  end, { desc = "Choose a Codex account for this project" })
end

return M
