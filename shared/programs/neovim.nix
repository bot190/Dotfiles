# Neovim via nixvim (github:nix-community/nixvim): code navigation for Python,
# Rust and Go. Needs nixvim's Home Manager module imported alongside this file;
# flake.nix does that for homeModules.terminal and ingvar.
{ pkgs, ... }:

{
  programs.nixvim = {
    enable = true;
    defaultEditor = true;
    viAlias = true;
    vimAlias = true;
    withRuby = false;
    withPython3 = false;

    # Build Neovim's packages from this flake's nixpkgs (the `follows` in
    # flake.nix), set explicitly so nixvim doesn't warn that its pin moved.
    nixpkgs.source = pkgs.path;

    globals.mapleader = " ";

    opts = {
      number = true;
      relativenumber = true;
      signcolumn = "yes";
      ignorecase = true;
      smartcase = true;
      undofile = true;
      mouse = "a";

      # Fold by Treesitter syntax in every language with a folds query (LSP
      # folding would only cover Go and Rust: basedpyright has none).
      foldmethod = "expr";
      foldexpr = "v:lua.vim.treesitter.foldexpr()";
      foldtext = ""; # first line of the fold, with its highlighting
      foldlevelstart = 99; # open files unfolded
    };

    colorschemes.tokyonight.enable = true;

    # Language servers come from nixpkgs and are put on Neovim's PATH, so
    # they work in any checkout. Rust and Go toolchains still come from the
    # project (rust-analyzer runs the project's cargo).
    lsp = {
      servers = {
        basedpyright.enable = true;
        rust_analyzer.enable = true;
        gopls.enable = true;
      };
      keymaps = [
        {
          key = "gd";
          lspBufAction = "definition";
        }
        {
          key = "gD";
          lspBufAction = "declaration";
        }
        {
          key = "gt";
          lspBufAction = "type_definition";
        }
        {
          key = "K";
          lspBufAction = "hover";
        }
        {
          key = "<leader>rn";
          lspBufAction = "rename";
        }
        {
          key = "<leader>ca";
          lspBufAction = "code_action";
        }
        {
          key = "gr";
          action = "<cmd>Telescope lsp_references<cr>";
        }
        {
          key = "gi";
          action = "<cmd>Telescope lsp_implementations<cr>";
        }
      ];
    };

    keymaps = [
      {
        key = "<leader>e";
        action = "<cmd>Neotree toggle reveal<cr>";
        options.desc = "File tree";
      }
    ];

    plugins = {
      # File tree sidebar. Also opens for `nvim <dir>` in place of netrw.
      neo-tree = {
        enable = true;
        settings = {
          close_if_last_window = true;
          filesystem = {
            follow_current_file.enabled = true;
            use_libuv_file_watcher = true;
            hijack_netrw_behavior = "open_current";
          };
        };
      };

      # Default server configs (root markers, filetypes) for the servers above.
      lspconfig.enable = true;

      treesitter = {
        enable = true;
        highlight.enable = true;
        indent.enable = true;
        grammarPackages = with pkgs.vimPlugins.nvim-treesitter.builtGrammars; [
          bash
          go
          gomod
          json
          lua
          markdown
          nix
          python
          rust
          toml
          vim
          vimdoc
          yaml
        ];
      };

      telescope = {
        enable = true;
        extensions.fzf-native.enable = true;
        keymaps = {
          "<leader>ff" = "find_files";
          "<leader>fg" = "live_grep";
          "<leader>fb" = "buffers";
          "<leader>fs" = "lsp_document_symbols";
          "<leader>fS" = "lsp_dynamic_workspace_symbols";
          "<leader>fd" = "diagnostics";
        };
      };

      blink-cmp.enable = true;
      which-key.enable = true;
      gitsigns.enable = true;
      lualine.enable = true;
      web-devicons.enable = true;
    };
  };
}
