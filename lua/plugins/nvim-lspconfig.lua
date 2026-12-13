return {
  "neovim/nvim-lspconfig",
  dependencies = {
    "hrsh7th/cmp-nvim-lsp",
  },
  config = function()
    -- Build-script stderr arrives as LSP "stderr" notifications, which the default WARN
    -- level writes verbatim; proto-heavy workspaces grew this log past 400MB.
    vim.lsp.log.set_level('ERROR')

    -- Apply cmp-nvim-lsp capabilities to ALL servers
    vim.lsp.config('*', {
      capabilities = require('cmp_nvim_lsp').default_capabilities(),
    })

    -- Configure individual servers (merges with defaults from nvim-lspconfig's lsp/ directory)
    vim.lsp.config('pyright', {
      settings = {
        python = {
          analysis = {
            typeCheckingMode = "basic",
            autoSearchPaths = true,
            useLibraryCodeForTypes = true,
            diagnosticMode = "workspace",
          },
        },
      },
    })

    vim.lsp.config('clangd', {
      cmd = {
        "clangd",
        "--background-index",
        "--clang-tidy",
        "--header-insertion=iwyu",
        "--completion-style=detailed",
        "--function-arg-placeholders",
        "--fallback-style=llvm",
      },
      init_options = {
        usePlaceholders = true,
        completeUnimported = true,
        clangdFileStatus = true,
      },
    })

    -- rust-analyzer inherits nvim's environment when it spawns, and direnv.vim exports
    -- the flake devshell from a VimEnter job that lands ~1s later. Attaching before that
    -- export gives the server no cargo on PATH, so it roots itself at the crate instead
    -- of the workspace and proto build scripts panic for want of their env vars, leaving
    -- every cross-crate definition unresolvable. Hold the spawn until cargo shows up.
    local direnv_waiters = {}

    local function release_waiters()
      if vim.fn.executable('cargo') ~= 1 then return end
      local waiters = direnv_waiters
      direnv_waiters = {}
      for _, cb in ipairs(waiters) do
        pcall(cb)
      end
    end

    vim.api.nvim_create_autocmd('User', {
      pattern = 'DirenvLoaded',
      -- A DirenvLoaded for some other directory says nothing about this buffer's
      -- toolchain, so waiters are released on cargo appearing, not on the event.
      callback = release_waiters,
    })

    -- direnv.vim only exports for the cwd, on VimEnter and DirChanged. A Rust file opened
    -- from an unrelated cwd therefore never gets one, so load that buffer's own .envrc.
    local function load_envrc(dir)
      vim.system(
        { 'direnv', 'export', 'json' },
        { cwd = dir, text = true },
        vim.schedule_wrap(function(out)
          if out.code == 0 and out.stdout and out.stdout ~= '' then
            local ok, env = pcall(vim.json.decode, out.stdout)
            if ok and type(env) == 'table' then
              for k, v in pairs(env) do
                if type(v) == 'string' then vim.env[k] = v end
              end
            end
          end
          release_waiters()
        end)
      )
    end

    local function on_env_ready(fname, fn)
      local fired = false
      local function once()
        if fired then return end
        fired = true
        fn()
      end

      local envrc = vim.fs.find('.envrc', { path = fname, upward = true })[1]
      if vim.fn.executable('cargo') == 1 or not envrc then
        return once()
      end

      table.insert(direnv_waiters, once)
      load_envrc(vim.fs.dirname(envrc))
      -- Don't strand the buffer without an LSP if the export never reports.
      vim.defer_fn(once, 10000)
    end

    -- Nearest ancestor manifest declaring [workspace]; resolved by reading manifests
    -- rather than shelling out to `cargo metadata`, so it works before the devshell
    -- exists and returns synchronously.
    local function workspace_root(fname)
      local crate = vim.fs.root(fname, { 'Cargo.toml' })
      if not crate then
        return vim.fs.root(fname, { 'rust-project.json' })
          or vim.fs.dirname(vim.fs.find('.git', { path = fname, upward = true })[1] or fname)
      end

      -- The repo boundary caps the walk: without it a stray manifest above the checkout
      -- would keep the loop reading Cargo.toml files toward /.
      local boundary = vim.fs.dirname(vim.fs.find('.git', { path = crate, upward = true })[1] or crate)

      local root, dir = crate, crate
      while dir ~= boundary do
        local parent = vim.fs.dirname(dir)
        if not parent or parent == dir then break end
        local up = vim.fs.root(parent, { 'Cargo.toml' })
        if not up then break end

        local ok, lines = pcall(vim.fn.readfile, up .. '/Cargo.toml')
        if ok then
          for _, line in ipairs(lines) do
            if line:match('^%s*%[workspace%]') then
              root = up
              break
            end
          end
        end
        dir = up
      end
      return root
    end

    vim.lsp.config('rust_analyzer', {
      root_dir = function(bufnr, on_dir)
        local fname = vim.api.nvim_buf_get_name(bufnr)
        on_env_ready(fname, function()
          on_dir(workspace_root(fname))
        end)
      end,
      settings = {
        ["rust-analyzer"] = {
          imports = {
            granularity = { group = "module" },
            prefix = "self",
          },
          cargo = {
            buildScripts = { enable = true },
            -- Own target dir: sharing ./target makes every check block on the same
            -- cargo lock a terminal build holds, and the resulting churn under
            -- target/ feeds back as file-watch events that retrigger the reload.
            targetDir = true,
          },
          procMacro = { enable = true },
          checkOnSave = true,
          check = {
            command = "check",
          },
          files = {
            exclude = { "target", ".direnv", ".worktrees", ".git" },
          },
          diagnostics = {
            enable = true,
          },
          inlayHints = {
            bindingModeHints = { enable = true },
            chainingHints = { enable = true },
            closingBraceHints = { enable = true },
            closureReturnTypeHints = { enable = "with_block" },
            lifetimeElisionHints = { enable = "skip_trivial" },
            parameterHints = { enable = true },
            typeHints = { enable = true },
          },
        },
      },
    })

    -- nil_ls uses defaults from nvim-lspconfig (cmd = {'nil'}, filetypes = {'nix'})

    -- Enable all desired servers (silently skips if binary not on PATH)
    vim.lsp.enable({ 'pyright', 'clangd', 'rust_analyzer', 'nil_ls' })

    -- Set up keybindings when LSP attaches
    vim.api.nvim_create_autocmd('LspAttach', {
      group = vim.api.nvim_create_augroup('UserLspConfig', {}),
      callback = function(ev)
        local opts = { buffer = ev.buf, silent = true }

        -- Enable inlay hints (VSCode-like type/parameter hints)
        local client = vim.lsp.get_client_by_id(ev.data.client_id)
        if client and client:supports_method('textDocument/inlayHint') then
          vim.lsp.inlay_hint.enable(true, { bufnr = ev.buf })
        end

        vim.keymap.set('n', 'gd', vim.lsp.buf.definition, opts)
        vim.keymap.set('n', 'gD', vim.lsp.buf.type_definition, opts)
        vim.keymap.set('n', 'K', vim.lsp.buf.hover, opts)
        vim.keymap.set('n', 'gr', vim.lsp.buf.references, opts)
        vim.keymap.set('n', '<leader>rn', vim.lsp.buf.rename, opts)
        vim.keymap.set('n', '<leader>ca', vim.lsp.buf.code_action, opts)
        vim.keymap.set('n', '<leader>lf', function()
          vim.lsp.buf.format({ async = true })
        end, { buffer = ev.buf, silent = true, desc = "LSP Format" })
        vim.keymap.set('n', '<leader>d', vim.diagnostic.open_float, opts)
        vim.keymap.set('n', ']d', vim.diagnostic.goto_next, opts)
        vim.keymap.set('n', '[d', vim.diagnostic.goto_prev, opts)
      end,
    })

    -- Configure diagnostics display
    vim.diagnostic.config({
      virtual_text = {
        prefix = '●',
        source = "if_many",
      },
      signs = true,
      underline = true,
      update_in_insert = false,
      severity_sort = true,
      float = {
        border = 'rounded',
        source = 'always',
        header = '',
        prefix = '',
      },
    })
  end,
}
