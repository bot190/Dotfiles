{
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

  # `git continue`: continue whichever rebase, merge, cherry-pick or revert is
  # in progress. --git-path resolves per-worktree state, so it works in
  # linked worktrees too.
  git-continue = pkgs.writeShellApplication {
    name = "git-continue";
    runtimeInputs = [ pkgs.git ];
    text = ''
      in_progress() { [ -e "$(git rev-parse --git-path "$1")" ]; }

      if in_progress rebase-merge || in_progress rebase-apply; then
        exec git rebase --continue
      elif in_progress MERGE_HEAD; then
        exec git merge --continue
      elif in_progress CHERRY_PICK_HEAD; then
        exec git cherry-pick --continue
      elif in_progress REVERT_HEAD; then
        exec git revert --continue
      fi

      echo "git continue: no rebase, merge, cherry-pick or revert in progress" >&2
      exit 1
    '';
  };
in
{
  imports = [
    ./programs/claude-code.nix
    ./programs/kubectl.nix
    ./programs/neovim.nix
    ./programs/tmux.nix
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
      llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.codex
      llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.claude-code
      llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.claude-agent-acp
      llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.codex-acp
      llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.codegraph
      llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.openspec
    ]
    # Linux-only: wl-clipboard is Wayland (macOS has pbcopy/pbpaste), and nmon
    # reads /proc.
    ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [
      wl-clipboard
      nmon
    ];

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

    bash = {
      enable = true;
      enableCompletion = true;

      shellAliases = {
        gs = "git status";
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
          continue = "!${pkgs.lib.getExe git-continue}";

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
