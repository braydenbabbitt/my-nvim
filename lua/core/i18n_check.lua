-- i18n Extraction Check Module
-- Runs the SAME command CI runs for the Social Scriptures monorepo:
--   pnpm run i18n:check
--     -> i18next --config ./i18next-parser.config.ts --fail-on-update --fail-on-warnings
-- and surfaces the result in the quickfix list.
--
-- Why this exists: `i18next-parser` is a whole-repo BATCH extractor, not an
-- LSP/linter, so nothing can underline its failures as you type. The live
-- "untranslated literal" layer is already handled by eslint-plugin-i18next via
-- the ESLint LSP. This command reproduces the batch check on demand.
--
-- The parser's warnings ("Key is not a string literal: <name>") carry NO file
-- or line, so a bare quickfix entry would not be navigable. For each such
-- warning we grep the repo for a `t(<name>` / `tMark(<name>` call site and emit
-- one jumpable quickfix entry per match, falling back to a non-jumpable note if
-- nothing is found. `--fail-on-update` (stale locale JSON) is reported as a
-- single informational entry, since the pre-commit hook normally regenerates
-- those files automatically.

local M = {}

-- Locate the monorepo root by walking up from the current buffer looking for
-- the i18next-parser config. Falls back to cwd. Keeps the command runnable from
-- any buffer in the repo.
local function find_repo_root()
  local start = vim.api.nvim_buf_get_name(0)
  if start == "" then
    start = vim.uv.cwd()
  end
  local found = vim.fs.find({ "pnpm-workspace.yaml" }, {
    upward = true,
    path = vim.fs.dirname(start),
  })[1]
  return found and vim.fs.dirname(found) or vim.uv.cwd()
end

-- Strip ANSI color escapes the parser writes to its output.
local function strip_ansi(s)
  return (s:gsub("\27%[[0-9;]*m", ""))
end

-- Resolve a dynamic-key warning to jumpable quickfix items by grepping the repo
-- for the identifier used as a `t()`/`tMark()` argument. Returns a list of
-- quickfix entries (possibly empty).
local function resolve_key_sites(root, key)
  local items = {}
  -- Match `t(KEY` or `tMark(KEY` where KEY is the bare identifier the parser
  -- reported (word-boundary anchored so `title` doesn't match `subtitle`).
  local pattern = "\\b(t|tMark)\\(\\s*" .. key .. "\\b"
  local out = vim.system({
    "rg",
    "--vimgrep",
    "--type-add",
    "ts:*.{ts,tsx}",
    "-t",
    "ts",
    "-g",
    "!**/node_modules/**",
    pattern,
    root,
  }, { text = true }):wait()

  for line in vim.gsplit(out.stdout or "", "\n", { trimempty = true }) do
    -- rg --vimgrep => file:lnum:col:text
    local file, lnum, col, text = line:match("^(.-):(%d+):(%d+):(.*)$")
    if file then
      table.insert(items, {
        filename = file,
        lnum = tonumber(lnum),
        col = tonumber(col),
        text = string.format("i18n dynamic key '%s' — not statically extractable: %s", key, vim.trim(text)),
        type = "W",
      })
    end
  end

  if #items == 0 then
    -- No site found (e.g. the warning came from a doc comment). Keep a
    -- non-jumpable note so the warning is not silently dropped.
    table.insert(items, {
      filename = "",
      lnum = 0,
      col = 0,
      text = string.format("i18n dynamic key '%s' — not statically extractable (source site not located)", key),
      type = "W",
    })
  end
  return items
end

-- Parse the parser's combined output into quickfix items.
local function parse_output(root, combined)
  local items = {}
  local stale = false
  for raw in vim.gsplit(combined, "\n", { trimempty = true }) do
    local line = strip_ansi(raw)
    local key = line:match("%[warning%]%s*Key is not a string literal:%s*(.+)$")
    if key then
      vim.list_extend(items, resolve_key_sites(root, vim.trim(key)))
    elseif line:find("Some translation values were updated") or line:find("failOnUpdate") then
      stale = true
    end
  end
  if stale then
    table.insert(items, {
      filename = "",
      lnum = 0,
      col = 0,
      text = "i18n locale files are out of date — run :I18nExtract (pre-commit normally does this automatically)",
      type = "I",
    })
  end
  return items
end

-- Run `pnpm run i18n:check` asynchronously and populate the quickfix list.
function M.run()
  local root = find_repo_root()
  vim.notify("Running i18n extraction check…", vim.log.levels.INFO, { title = "i18n" })

  vim.system(
    { "pnpm", "run", "i18n:check" },
    { cwd = root, text = true },
    vim.schedule_wrap(function(res)
      local combined = (res.stdout or "") .. "\n" .. (res.stderr or "")
      local items = parse_output(root, combined)

      if res.code == 0 then
        -- Clear any prior results and report success.
        vim.fn.setqflist({}, "r", { title = "i18n check", items = {} })
        vim.notify("i18n extraction check passed ✔", vim.log.levels.INFO, { title = "i18n" })
        return
      end

      if #items == 0 then
        -- Non-zero exit but nothing parsed — surface raw tail so the failure
        -- is never hidden.
        local tail = {}
        for l in vim.gsplit(strip_ansi(combined), "\n", { trimempty = true }) do
          table.insert(tail, l)
        end
        items = {
          {
            filename = "",
            lnum = 0,
            col = 0,
            text = "i18n check failed: " .. (tail[#tail] or "unknown error"),
            type = "E",
          },
        }
      end

      vim.fn.setqflist({}, "r", { title = "i18n check", items = items })
      vim.cmd("copen")
      vim.notify(
        string.format("i18n extraction check failed (%d issue%s)", #items, #items == 1 and "" or "s"),
        vim.log.levels.WARN,
        { title = "i18n" }
      )
    end)
  )
end

-- Regenerate the locale files (the fix for a `--fail-on-update` failure).
function M.extract()
  local root = find_repo_root()
  vim.notify("Extracting i18n keys…", vim.log.levels.INFO, { title = "i18n" })
  vim.system(
    { "pnpm", "run", "i18n:extract" },
    { cwd = root, text = true },
    vim.schedule_wrap(function(res)
      local level = res.code == 0 and vim.log.levels.INFO or vim.log.levels.WARN
      local msg = res.code == 0 and "i18n keys extracted ✔" or "i18n extract failed — see :messages"
      if res.code ~= 0 then
        vim.notify(strip_ansi(res.stderr or res.stdout or ""), vim.log.levels.ERROR, { title = "i18n" })
      end
      vim.notify(msg, level, { title = "i18n" })
    end)
  )
end

vim.api.nvim_create_user_command("I18nCheck", M.run, {
  desc = "Run the CI i18next extraction check and populate the quickfix list",
})
vim.api.nvim_create_user_command("I18nExtract", M.extract, {
  desc = "Regenerate i18n locale files (fixes an i18n out-of-date failure)",
})

return M
