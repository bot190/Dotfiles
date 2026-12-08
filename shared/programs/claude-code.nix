{ lib, pkgs, ... }:

let
  # Keys forced into ~/.claude/settings.json on every switch.
  #
  # idleCompaction: claude-agent-acp runs /compact on a session left idle ~54 min,
  # just before its 1h prompt cache expires. `false` turns only that off; compaction
  # when the context window fills up still happens.
  settings = {
    idleCompaction = false;
  };

  settingsJson = pkgs.writeText "claude-settings-overrides.json" (builtins.toJSON settings);
in
{
  # Merge rather than own the file: Claude Code, aoe and `/config` all write to
  # settings.json, so a read-only Home Manager symlink would break them.
  home.activation.claudeCodeSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    claude_settings="$HOME/.claude/settings.json"
    run mkdir -p "$HOME/.claude"
    if [ ! -e "$claude_settings" ]; then
      run cp ${settingsJson} "$claude_settings"
      run chmod 600 "$claude_settings"
    elif ${lib.getExe pkgs.jq} -e 'type == "object"' "$claude_settings" >/dev/null 2>&1; then
      claude_settings_tmp="$(mktemp "$claude_settings.XXXXXX")"
      ${lib.getExe pkgs.jq} --slurpfile o ${settingsJson} '. * $o[0]' "$claude_settings" > "$claude_settings_tmp"
      chmod --reference="$claude_settings" "$claude_settings_tmp"
      if ! cmp -s "$claude_settings_tmp" "$claude_settings"; then
        run mv "$claude_settings_tmp" "$claude_settings"
      fi
      # Left behind when unchanged or on a dry run.
      rm -f "$claude_settings_tmp"
    else
      warnEcho "$claude_settings is not a JSON object; not setting Claude Code overrides"
    fi
  '';
}
