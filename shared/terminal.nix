{
  agent-of-empires,
  config,
  github-keys,
  llm-agents,
  pkgs,
  ...
}:

let
  # Prints the first SSH agent key that is also registered on GitHub, in the
  # `key::<pubkey>` form git expects from gpg.ssh.defaultKeyCommand.
  # The GitHub key list is the `github-keys` flake input, pinned in flake.lock.
  git-signing-key = pkgs.writeShellApplication {
    name = "git-signing-key";
    runtimeInputs = with pkgs; [
      gnugrep
      openssh
    ];
    text = ''
      # Compare on "type base64" only; comments differ between agent and GitHub.
      while read -r type blob _; do
        if grep -qxF "$type $blob" ${github-keys}; then
          echo "key::$type $blob"
          exit 0
        fi
      done < <(ssh-add -L)

      echo "git-signing-key: no agent key matches ${github-keys}" >&2
      exit 1
    '';
  };
in
{
  imports = [
    ./programs/claude-code.nix
    ./programs/kubectl.nix
  ];

  # Defaults only: hosts (and the NixOS Home Manager module) may set these.
  home.username = pkgs.lib.mkDefault "ben";
  home.homeDirectory = pkgs.lib.mkDefault (
    (if pkgs.stdenv.hostPlatform.isDarwin then "/Users/" else "/home/") + config.home.username
  );

  home.packages =
    with pkgs;
    [
      ripgrep
      fd
      bat
      jless
      jq
      xan
      home-manager
      hyperfine
      kubectl-rook-ceph
      kubernetes-helm
      fluxcd
      git-agecrypt
      unzip
      uv
      sops
      go-task
      gh
      ssh-agent-switcher
      agent-of-empires.packages.${pkgs.stdenv.hostPlatform.system}.aoe-with-web
      llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.codex
      llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.claude-code
      llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.claude-agent-acp
      llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.codex-acp
      llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.codegraph
      llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.openspec
    ]
    # Wayland-only; macOS has pbcopy/pbpaste.
    ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [ wl-clipboard ];

  programs = {
    atuin = {
      enable = true;
      enableBashIntegration = true;
      daemon.enable = true;
      settings = {
        filter_mode_shell_up_key_binding = "session";
        sync_frequency = "10m";
        sync_address = "https://atuin.k8s.vroengard.net";
        auto_sync = true;
      };
    };

    direnv = {
      enable = true;
      enableBashIntegration = true;
      nix-direnv.enable = true;
    };

    neovim = {
      enable = true;
      defaultEditor = true;
      withRuby = false;
      withPython3 = false;
    };

    bash = {
      enable = true;
      enableCompletion = true;

      shellAliases = {
        gs = "git status";
        git-continue = "_git_continue";
        l = "ls -lah";
      };

      profileExtra = ''
        # Debian's /etc/profile resets PATH, and nix-daemon.sh skips itself when its run-once
        # guard is inherited (tmux, aoe panes), so restore the nix profile if it went missing.
        case ":$PATH:" in
          *":$HOME/.nix-profile/bin:"*) ;;
          *)
            unset __ETC_PROFILE_NIX_SOURCED
            . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
            ;;
        esac
      ''
      # The same reset drops home.sessionPath entries, and hm-session-vars.sh
      # has its own inherited run-once guard. Re-source it only when its PATH
      # entries are actually missing, so nested shells don't duplicate them.
      + pkgs.lib.optionalString (config.home.sessionPath != [ ]) ''

        case ":$PATH:" in
          *":${builtins.head config.home.sessionPath}:"*) ;;
          *)
            unset __HM_SESS_VARS_SOURCED
            . "${config.home.sessionVariablesPackage}/etc/profile.d/hm-session-vars.sh"
            ;;
        esac
      ''
      + ''

        if [ -n "''${SSH_CONNECTION:-}" ]; then
          "${pkgs.lib.getExe pkgs.ssh-agent-switcher}" --daemon 2>/dev/null || true
          export SSH_AUTH_SOCK="/tmp/ssh-agent.${config.home.username}"
        fi
      '';

      bashrcExtra = ''
        ## Allow calling with or without number of commits to show
        function gl {
            if [ -n "$1" ]; then
                git --no-pager log -n "$1"
            else
                git --no-pager log -n 2
            fi
        }


        _git_continue ()
        {
            repo_path=$(git rev-parse --git-dir)

            if [ $? -ne 0 ]; then
                exit $?
            fi

            if [ -d "$\{repo_path}/rebase-merge" ]; then
                git rebase --continue
            elif [ -d "$\{repo_path}/rebase-apply" ]; then
                git rebase --continue
            elif [ -f "$\{repo_path}/MERGE_HEAD" ]; then
                git merge --continue
            elif [ -f "$\{repo_path}/CHERRY_PICK_HEAD" ]; then
                git cherry-pick --continue
            elif [ -f "$\{repo_path}/REVERT_HEAD" ]; then
                git revert --continue
            else
                echo "No something in progress?"
            fi
        }
      '';
    };

    eza = {
      enable = true;
      enableBashIntegration = true;
      git = true;
      colors = "auto";
      icons = "auto";
    };

    git = {
      enable = true;
      settings = {
        user = {
          name = "Ben Beauregard";
          # A default, so flakes building on this one can set a work email.
          email = pkgs.lib.mkDefault "bot190@gmail.com";
        };
        alias = {
          branch-name = "!git rev-parse --abbrev-ref HEAD";
          update = "!git pull origin $(git branch-name)";
          fpush = "push --force";
          amend = "!git commit --amend --no-edit --date=now";

          cdiff = "git diff --cached";
          scommit = "commit -s";
        };
        init.defaultBranch = "main";
        gpg.ssh.defaultKeyCommand = "${pkgs.lib.getExe git-signing-key}";
        push = {
          autoSetupRemote = true;
        };
        credential = {
          # Holds tokens from git-credential-oauth in memory so the browser
          # login happens once per 12h, not on every fetch. mkBefore so git
          # asks the cache before the oauth helper.
          helper = pkgs.lib.mkBefore [ "cache --timeout 43200" ];
          # Forgejo, HTTPS only. The client ID is Forgejo's built-in public
          # (PKCE, no secret) git-credential-oauth app, so it isn't sensitive.
          "https://git.k8s.vroengard.net" = {
            oauthClientId = "a4792ccc-144e-407e-86c9-5e7d8d9c3269";
            oauthScopes = "read_repository write_repository";
            oauthAuthURL = "/login/oauth/authorize";
            oauthTokenURL = "/login/oauth/access_token";
          };
        };
      };

      signing = {
        format = "ssh";
        signByDefault = true;
        # Resolved at signing time via gpg.ssh.defaultKeyCommand below.
        key = null;
      };
    };

    git-credential-oauth.enable = true;

    starship = {
      enable = true;
      settings = {
        add_newline = false;
        format = "$time $sudo\\[$hostname:$directory\\] $git_branch$git_metrics$git_status$status$cmd_duration$character";
        cmd_duration.format = "[$duration](bold yellow)";
        directory.format = "[$path]($style)[$read_only]($read_only_style)";
        directory.truncate_to_repo = false;
        git_branch.format = "[$branch(:$remote_branch)]($style)";
        git_commit.disabled = true;
        git_metrics.format = "((\\([+$added]($added_style))(/[-$deleted]($deleted_style))\\))";
        git_metrics.disabled = false;
        git_status.format = "$ahead_behind$staged";
        hostname.ssh_symbol = "🌐";
        hostname.format = "[$ssh_symbol](bold blue)[$hostname]($style)";
        status.disabled = false;
        sudo.disabled = false;
        time.format = "[$time]($style)";
        time.style = "blue";
        time.disabled = false;
      };
    };

    tmux = {
      baseIndex = 1;
      enable = true;
      historyLimit = 10000;
      keyMode = "vi";
      mouse = true;
      prefix = "C-a";
      terminal = "screen-256color";

      extraConfig = ''
        # Split panes while preserving the current working directory.
        bind | split-window -h -c '#{pane_current_path}'
        bind - split-window -v -c '#{pane_current_path}'
        unbind '"'
        unbind %

        # Switch panes with Alt-arrow without the prefix.
        bind -n M-Left select-pane -L
        bind -n M-Right select-pane -R
        bind -n M-Up select-pane -U
        bind -n M-Down select-pane -D

        # Reload the Home Manager generated configuration with <prefix>-r.
        bind-key r source-file ~/.config/tmux/tmux.conf \; display-message "tmux.conf reloaded"

        # Save the current pane's history to a prompted filename.
        bind-key P command-prompt -p 'save history to filename:' -I '~/tmux.history' 'capture-pane -S -; save-buffer %1 ; delete-buffer'

        # Window status.
        set -g status-bg black
        set -g status-fg white
        set-option -g status-justify centre
        set-option -g status-left '#{prefix_highlight}#[fg=green,bg=black][#[bg=black,fg=cyan]#S#[fg=green]] #[fg=white]#T'
        set-option -g status-left-length 20

        setw -g automatic-rename on
        set-window-option -g window-status-format '#[fg=cyan,dim]#I#[fg=blue]:#[default]#W#[fg=grey,dim]#F'
        set-window-option -g window-status-current-format '#[bg=black,fg=cyan,bold]#I#[bg=black,fg=cyan]:#[fg=blue]#W#[fg=dim]#F'

        set -g status-right '#[fg=green][#[fg=white]#{network_bandwidth}#[fg=green]] #[fg=green][#{cpu_fg_color}#{cpu_percentage}#[fg=green]] #{battery_status_bg}Batt:#{battery_percentage} #{battery_remain} #[fg=green] [#[fg=blue]%Y-%m-%d #[fg=blue]%H:%M#[fg=green]]'
        set -g status-right-length 150
        set -g @batt_remain_short 'true'

        set -g allow-rename off

        # Plugins from the reference configuration.
        set -g @plugin 'tmux-plugins/tmux-cpu'
        set -g @plugin 'jbnicolai/tmux-fpp'
        set -g @plugin 'tmux-plugins/tmux-prefix-highlight'
        set -g @plugin 'tmux-plugins/tmux-sidebar'
        set -g @plugin 'odedlaz/tmux-status-variables'
        set -g @plugin 'tmux-plugins/tmux-resurrect'
        set -g @plugin 'tmux-plugins/tmux-battery'
        set -g @plugin 'xamut/tmux-network-bandwidth'

        set -g @resurrect-processes 'nmon'

        if "test ! -d ~/.config/tmux/plugins/tpm" \
          "run 'git clone https://github.com/tmux-plugins/tpm ~/.config/tmux/plugins/tpm && ~/.config/tmux/plugins/tpm/bin/install_plugins'"

        # Initialize TPM last so it can discover every plugin declaration.
        run '~/.config/tmux/plugins/tpm/tpm'
      '';
    };

    zoxide = {
      enable = true;
      enableBashIntegration = true;
    };

    # Coding agent that works with local models (OpenAI-compatible
    # endpoints); providers are configured per machine via
    # programs.opencode.settings.
    opencode = {
      enable = true;
      package = llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.opencode;
    };
  };

}
