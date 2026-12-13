# treesitter-main-migration

**Goal:** Migrate `nvim-treesitter` from the deprecated `master` branch to the
`main` branch so it works correctly on Neovim 0.12, fixing the
`treesitter.lua:196: attempt to call method 'range' (a nil value)` crash that
fires when opening markdown files (triggered by render-markdown.nvim parsing
injections through the legacy query predicates).

- [-] 1. Plan
- [ ] 2. Identify code changes
- [ ] 3. Implement
- [ ] 4. Cleanup

## Context & decisions

### The problem

The environment runs **Neovim 0.12.1**. The treesitter plugin spec in
`lua/plugins/treesitter.lua` is written entirely against the legacy `master`
branch API: it calls `require("nvim-treesitter.configs").setup(opts)` and passes
the old monolithic option table (`highlight`, `incremental_selection`,
`ensure_installed`, `auto_install`). The `master` branch is locked/deprecated and
its query predicates (`query_predicates.lua`) are incompatible with the treesitter
core in Neovim 0.11+/0.12. render-markdown.nvim parses markdown injections on
buffer open, which drives the legacy predicate code into calling a `:range()`
method that no longer exists on the node objects core hands back — hence the
crash. The bug is in the treesitter setup, not in render-markdown; render-markdown
is merely the first thing that exercises injection parsing.

### The approach chosen

Migrate to the `main` branch of nvim-treesitter. The maintainers describe `main`
as "a full, incompatible rewrite — treat it as a different plugin you set up from
scratch." On Neovim 0.12 it is the correct and only supported branch. This is the
durable fix; pinning `master` to an older commit was considered and rejected
because `master` will never receive 0.12 fixes.

### What changes conceptually

The plugin no longer owns highlighting, selection, or a config table. Instead:

- **Spec**: track `branch = "main"`, keep `build = ":TSUpdate"`, and set
  `lazy = false` — the `main` branch explicitly does not support lazy-loading, so
  the current `event`/`cmd`/`keys` lazy-loading triggers must be removed.
- **setup()**: optional and minimal — only configures `install_dir`. The old
  option table is gone. We will keep an explicit `install_dir` of
  `stdpath("data") .. "/site"` (the documented default) for clarity.
- **Parser install** replaces `ensure_installed`: call
  `require("nvim-treesitter").install({ ...list... })`. It is async and a no-op
  for already-installed parsers; our existing parser list carries over verbatim.
- **Highlighting** is now provided by Neovim core, enabled per buffer via a
  `FileType` autocmd calling `vim.treesitter.start()`. This replaces the old
  `highlight = { enable = true }`. We will resolve the language with
  `vim.treesitter.language.get_lang()` and guard with `pcall` so filetypes without
  a parser don't error.
- **`auto_install`** has no direct equivalent; we replicate the useful part
  (install-on-demand for the current filetype) inside the same `FileType` autocmd,
  using `get_available()` + `install()` when the parser is missing. This keeps the
  prior `auto_install = true` behavior.
- **`incremental_selection`** is removed from the plugin. Neovim 0.12 ships a
  built-in treesitter incremental selection with default visual-mode keymaps
  (`an`/`in` to grow/shrink, `]n`/`[n`, plus sibling motions), so the feature is
  retained for free with no config. The old plugin keymaps
  (`init_selection`/`node_incremental` on `<C-space>`, `node_decremental` on
  `<bs>`) go away.
- **`additional_vim_regex_highlighting = false`** has no replacement option;
  treesitter highlighting simply replaces regex syntax by default when
  `vim.treesitter.start()` runs, so the intent is preserved by doing nothing.

### Affected files (to confirm in Phase 2)

- `lua/plugins/treesitter.lua` — the rewrite (primary change).
- `lua/plugins/markdown.lua` — depends on nvim-treesitter; verify the dependency
  reference still resolves and nothing assumes the old API.
- `lua/core/keymaps.lua` — has a visual-mode `<C-space>` → `<Esc>` mapping and a
  `<C-space>` note; confirm it doesn't collide with the new built-in selection
  keymaps (it shouldn't — built-ins use `an`/`in`/`]n`/`[n`). Likely no edit,
  just verification.
- `lua/core/options.lua` / `lua/core/autocmds.lua` — already carry comments
  referencing the treesitter foldexpr/highlight move; verify comments still
  describe reality after the rewrite. Likely comment-only or no edit.
- `lazy-lock.json` — will update when the branch/commit changes; this is a
  generated lockfile, not a hand edit.

### Open questions / risks

- `get_available()` is documented in a community migration discussion, not the
  README — verify it exists in the pinned `main` version during Phase 3; fall back
  to a plain `install()` of the ensured list if it's absent.
- After switching branches, parsers compiled against `master` may be stale;
  `:TSUpdate` (run via `build`) must recompile them. A manual `:TSUpdate` may be
  needed on first launch.
- Built-in incremental selection keymaps are 0.12-only; this is fine here
  (0.12.1) but is the reason `lazy = false` and the version assumption matter.

### Verification plan

Open a `.md` file and confirm no treesitter error; confirm syntax highlighting is
active (`:lua print(vim.treesitter.highlighter.active[vim.api.nvim_get_current_buf()])`
or visually); confirm render-markdown renders; confirm `an`/`in` grow/shrink a
selection in visual mode; run `:checkhealth nvim-treesitter`.
