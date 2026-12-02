# Declarative Agent of Empires plugins.
#
# Each plugin is a derivation whose output is an installed plugin tree (an
# `aoe-plugin.toml` plus a prebuilt worker under `.aoe-build/`), with passthru
# `pluginId`, `manifestHash` and `capabilities`. The tree is symlinked into
# aoe's plugin directory, where the daemon discovers it at startup.
#
# aoe only runs an external plugin whose capability grant in config.toml matches
# the manifest's hash and capability set. config.toml is aoe's own mutable state
# (plugin settings, toggles, everything else), so it can't be a Home Manager
# file: activation edits just the `grant` key of each managed plugin instead.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.aoe;
  appDir = "${config.xdg.configHome}/agent-of-empires";

  grants = map (p: {
    id = p.pluginId;
    manifest_hash = p.manifestHash;
    inherit (p) capabilities;
  }) cfg.plugins;

  python = pkgs.python3.withPackages (ps: [ ps.tomlkit ]);

  grantScript = pkgs.writeText "aoe-plugin-grants.py" ''
    import datetime, json, os, sys, tempfile
    import tomlkit

    path, grants = sys.argv[1], json.loads(sys.argv[2])
    doc = tomlkit.parse(open(path).read()) if os.path.exists(path) else tomlkit.document()
    if "plugins" not in doc:
        doc["plugins"] = tomlkit.table(is_super_table=True)
    plugins = doc["plugins"]

    changed = []
    for g in grants:
        if g["id"] not in plugins:
            plugins[g["id"]] = tomlkit.table()
        entry = plugins[g["id"]]
        old = entry.get("grant")
        if (old is not None and old.get("manifest_hash") == g["manifest_hash"]
                and set(old.get("capabilities", [])) == set(g["capabilities"])):
            continue
        grant = tomlkit.table()
        grant["manifest_hash"] = g["manifest_hash"]
        grant["capabilities"] = g["capabilities"]
        grant["granted_at"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
        entry["grant"] = grant
        changed.append(g["id"])

    if changed:
        directory = os.path.dirname(path)
        os.makedirs(directory, exist_ok=True)
        fd, tmp = tempfile.mkstemp(dir=directory, prefix=".config.toml.")
        with os.fdopen(fd, "w") as f:
            f.write(tomlkit.dumps(doc))
        os.chmod(tmp, 0o600)
        os.replace(tmp, path)
        print("aoe: granted capabilities for " + ", ".join(changed)
              + "; restart the daemon (aoe daemon --restart) to load them")
  '';
in
{
  options.programs.aoe.plugins = lib.mkOption {
    type = lib.types.listOf lib.types.package;
    default = [ ];
    description = ''
      Agent of Empires plugin trees to install. Their capabilities are granted
      automatically, so only list plugins you trust.
    '';
  };

  config = lib.mkIf (cfg.plugins != [ ]) {
    xdg.configFile = lib.listToAttrs (
      map (p: lib.nameValuePair "agent-of-empires/plugins/${p.pluginId}" { source = p; }) cfg.plugins
    );

    home.activation.aoePluginGrants = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${lib.getExe python} ${grantScript} \
        ${lib.escapeShellArg "${appDir}/config.toml"} \
        ${lib.escapeShellArg (builtins.toJSON grants)}
    '';
  };
}
