{ pkgs, ... }:

let
  # Not packaged in nixpkgs. Its script needs netstat and gawk (match() with an
  # array), which the host may not have, so put them on the plugin's PATH.
  tmux-network-bandwidth = pkgs.tmuxPlugins.mkTmuxPlugin {
    pluginName = "tmux-network-bandwidth";
    rtpFilePath = "tmux-network-bandwidth.tmux";
    version = "0-unstable-2020-04-02";
    src = pkgs.fetchFromGitHub {
      owner = "xamut";
      repo = "tmux-network-bandwidth";
      rev = "63c6b3283d537d9b86489c13b99ba0c65e0edac8";
      hash = "sha256-8FP7xdeRe90+ksQJO0sQ35OdH1BxVY7PkB8ZXruvSXM=";
    };
    postInstall = ''
      substituteInPlace $target/scripts/helpers.sh \
        --replace-fail 'PATH="/usr/local/bin:$PATH:/usr/sbin"' \
          'PATH="${
            pkgs.lib.makeBinPath [
              pkgs.coreutils
              pkgs.gawk
              pkgs.nettools
            ]
          }:$PATH"'
    '';
  };
in
{
  programs.tmux = {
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

      # The battery segment shows only when tmux-battery's battery_enabled.tmux
      # (loaded below) finds a battery; without one, the plugin prints
      # "Batt: -nan:-nan:-nan". No commas allowed inside the #{?...} branch.
      set -g status-right '#[fg=green][#[fg=white]#{network_bandwidth}#[fg=green]] #[fg=green][#[fg=white]CPU #{cpu_fg_color}#{cpu_percentage} #[fg=white]RAM #{ram_fg_color}#{ram_percentage}#[fg=green]] #{?#{==:#{@battery_exists},true},#{battery_color_status_bg}Batt:#{battery_percentage} #{battery_remain}#[bg=black] ,}#[fg=green][#[fg=blue]%Y-%m-%d #[fg=blue]%H:%M#[fg=green]]'
      set -g status-right-length 150
      set -g @batt_remain_short 'true'

      set -g allow-rename off

      set -g @resurrect-processes 'nmon'

      # Plugins come from Nix rather than TPM. They are loaded here, not
      # through programs.tmux.plugins, because Home Manager runs those before
      # extraConfig, and cpu, battery, prefix-highlight and network-bandwidth
      # substitute their #{...} placeholders into status-left/status-right
      # when they load, so those options must already be set.
      run-shell ${pkgs.tmuxPlugins.cpu.rtp}
      run-shell ${pkgs.tmuxPlugins.fpp.rtp}
      run-shell ${pkgs.tmuxPlugins.prefix-highlight.rtp}
      run-shell ${pkgs.tmuxPlugins.sidebar.rtp}
      run-shell ${pkgs.tmuxPlugins.resurrect.rtp}
      run-shell ${pkgs.tmuxPlugins.battery}/share/tmux-plugins/battery/battery_enabled.tmux
      run-shell ${pkgs.tmuxPlugins.battery.rtp}
      run-shell ${tmux-network-bandwidth.rtp}
    '';
  };
}
