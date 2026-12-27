{ config, lib, pkgs, ... }:
let
  sopsDir = "${config.home.homeDirectory}/.config/sops";
  # どちらも repo の外にあり、手で置く。暗号化したファイルも、この公開 repo には入れない
  secretsFile = "${sopsDir}/garden.yaml";
  ageKey = "${sopsDir}/age/keys.txt";

  forgejoHost = "git.jgs.me";
  forgejoKnownHosts = pkgs.writeText "forgejo-known-hosts" ''
    [${forgejoHost}]:2222 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIlwF4G2CA7MoQbdenj7Q5J1AtH699uyZBeOqShYyDdC
  '';
in
{
  home.packages = [
    # age-keygen。garden の鍵を作る時に使う
    pkgs.age
  ];

  sops = {
    age.keyFile = ageKey;
    defaultSopsFile = secretsFile;
    # ファイルは Nix の store の外にあるので、build の時には確認できない
    validateSopsFiles = false;
    secrets.forgejo_ssh_key.mode = "0600";
  };

  # まだ置いていない時は、失敗ではなく、何もしない
  systemd.user.services.sops-nix.Unit.ConditionPathExists = [
    secretsFile
    ageKey
  ];

  # module の activation は順番を指定していないので、新しい unit を読み込む前に動くことがある。
  # 復号に失敗しても他の設定は適用されるように、最後に動かして、失敗は make switch の失敗にする
  home.activation.sops-nix = lib.mkForce (
    lib.hm.dag.entryAfter [ "reloadSystemd" ] ''
      if [[ ! -e ${lib.escapeShellArg secretsFile} || ! -e ${lib.escapeShellArg ageKey} ]]; then
        echo "secrets: ${secretsFile} か ${ageKey} がないので、秘密は置かない"
      elif ${config.systemd.user.systemctlPath} --user show-environment >/dev/null 2>&1; then
        run ${config.systemd.user.systemctlPath} --user restart sops-nix.service
      else
        echo "secrets: systemd の user manager が動いていないので、秘密は次のログインで置く"
      fi
    ''
  );

  home.file.".ssh/config".text = ''
    # Home Manager が管理する (dotfiles の linux/secrets.nix)。手で足す設定は config.local に書く
    Include ~/.ssh/config.local

    # bot の鍵。秘密を置くまでは、認証に失敗する
    Host ${forgejoHost}
      User git
      Port 2222
      IdentityFile ${config.sops.secrets.forgejo_ssh_key.path}
      IdentitiesOnly yes
      GlobalKnownHostsFile ${forgejoKnownHosts}
      StrictHostKeyChecking yes
  '';
}
