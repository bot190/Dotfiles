# Welcome
Welcome to my dotfiles! They have taken on many forms over the years (and I'm sure will take on many more). Currently they are implemented as a Nix Flake with support for NixOS. In the future I hope to support Darwin-NIX (for work) and standalone home-manager for other linux based systems. 

## NixOS
I'm currently running NixOS on an HP Firefly G10A both to try out NixOS, as well as to have a reasonably powerful and long lasting linux laptop. This configuration will deploy the wonderful [Niri](https://github.com/YaLTeR/niri) window manager along with the following to create a full desktop environment:
* [Waybar](https://github.com/Alexays/Waybar)
* [Walker](https://github.com/abenz1267/walker) (Launcher with extras)
* [Hypridle](https://github.com/hyprwm/hypridle)
* [Hyprlock](https://github.com/hyprwm/hyprlock)

## Reusing this flake
Other flakes (e.g. a private one for work machines) can take this one as an input and build on its modules:

| Output | What it is |
|---|---|
| `nixosModules.common` | Nix settings and binary caches, the homelab CA, and an unfree allowlist hosts can extend via `dotfiles.allowedUnfree`. |
| `nixosModules.home-manager` | Home Manager as a NixOS module; set `home-manager.users.ben`. |
| `homeModules.terminal` | The shell/terminal setup (`shared/terminal.nix`), usable without passing extra args. |

```nix
inputs.dotfiles.url = "github:bot190/Dotfiles";
inputs.nixpkgs.follows = "dotfiles/nixpkgs";
```
