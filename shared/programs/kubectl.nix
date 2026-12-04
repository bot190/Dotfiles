{ pkgs, ... }:

let
  # Chosen from atuin history: the most-used kubectl verbs and resources.
  # Names follow the oh-my-zsh kubectl plugin where it has one.
  aliases = {
    k = "kubectl";
    kg = "kubectl get";
    kgp = "kubectl get pods";
    kgpv = "kubectl get pv";
    kgpvc = "kubectl get pvc";
    kgsec = "kubectl get secret";
    kgcm = "kubectl get configmap";
    kgs = "kubectl get svc";
    kghr = "kubectl get helmrelease";
    kgks = "kubectl get kustomization";
    kd = "kubectl describe";
    kdel = "kubectl delete";
    kdelp = "kubectl delete pod";
    kex = "kubectl exec -it";
    kl = "kubectl logs";
    klf = "kubectl logs -f";
    kpf = "kubectl port-forward";
    kaf = "kubectl apply -f";
  };
in
{
  home.packages = [ pkgs.kubectl ];

  programs.bash = {
    shellAliases = aliases;

    initExtra = ''
      # Set the current context's default namespace.
      kn() {
        kubectl config set-context --current --namespace "$1"
      }

      # Print a secret's data, base64-decoded.
      ksd() {
        kubectl -n "$1" get secret "$2" -o json | ${pkgs.lib.getExe pkgs.jq} '.data | map_values(@base64d)'
      }

      # Give the aliases kubectl's completion. complete_alias expands the alias
      # and defers to kubectl's lazily-loaded bash-completion spec.
      source ${pkgs.complete-alias}/bin/complete_alias
      complete -F _complete_alias ${pkgs.lib.concatStringsSep " " (builtins.attrNames aliases)}

      # Complete the namespace argument of the functions above.
      _kn_complete() {
        (( COMP_CWORD == 1 )) || return
        COMPREPLY=($(compgen -W "$(kubectl get namespaces -o name 2>/dev/null | cut -d/ -f2)" -- "''${COMP_WORDS[COMP_CWORD]}"))
      }
      complete -F _kn_complete kn ksd
    '';
  };
}
