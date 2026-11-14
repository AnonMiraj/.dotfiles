{
  config,
  lib,
  pkgs,
  inputs,
  ...
}: let
  piHashlineEdit = pkgs.buildNpmPackage rec {
    pname = "pi-hashline-edit";
    version = "0.6.0";

    # The upstream GitHub repo is gone (404), so fetch the published npm
    # tarball instead. Its gitHead is 259fcbf, the v0.6.0 release commit.
    src = pkgs.fetchurl {
      url = "https://registry.npmjs.org/pi-hashline-edit/-/pi-hashline-edit-${version}.tgz";
      hash = "sha256-aWup7F1P4FWE54waSA3y+gnLr73+zDn+t+voD8L5Xus=";
    };

    postPatch = ''
      cp ${./pi-hashline-edit/package-lock.json} package-lock.json
      cp ${./pi-hashline-edit/package.json} package.json
    '';

    npmDepsHash = "sha256-3LimhPRzJm/EoQmbtGHfLtUMTNh7qRUt6DrPOENutAU=";
    dontNpmBuild = true;

    installPhase = ''
      runHook preInstall
      mkdir -p $out
      cp -r index.ts src prompts README.md LICENSE node_modules $out/
      runHook postInstall
    '';
  };

  # Seed values for ~/.pi/agent/{settings,keybindings}.json. Pi owns these
  # files at runtime, so they are only written when missing (see activation).
  piSettings = builtins.toJSON {
    defaultProvider = "opencode-go";
    defaultModel = "deepseek-v4.1-flash";
    hideThinkingBlock = false;
    defaultThinkingLevel = "low";
    steeringMode = "all";
    followUpMode = "all";
    enableInstallTelemetry = false;
    packages = [
      "npm:@llblab/pi-telegram@0.55.1"
      "npm:@ff-labs/pi-fff@0.11.0"
      # Pinned to a commit: an unpinned git source tracks the default branch,
      # so a `pi install` would silently change the extension set.
      "git:github.com/AnonMiraj/pi-ask@15318e014bc55d3da8e2a2e151e2712285e6cb7c"
      "npm:@tintinweb/pi-tasks@0.9.0"
      "npm:@trevonistrevon/pi-loop@0.7.17"
      "npm:pi-web-access@0.38.0"
      # Same project as `programs.pi-web` (the flake input running the two
      # systemd services). This npm copy only supplies the /pi-web command
      # extension, so take its version from the flake input: an unpinned npm
      # source would reconcile to latest and skew against the daemon.
      "npm:@gang-of-beads/pi-web@${config.programs.pi-web.package.version}"
    ];
  };

  piKeybindings = builtins.toJSON {
    "tui.editor.cursorLeft" = ["left"];
    "tui.input.newLine" = ["shift+enter"];
    "app.models.clearAll" = ["ctrl+shift+x"];
  };
in {
  imports = [inputs.skills-flake.homeModules.default];

  home.packages = [
    inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.pi
    inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.skills
  ];

  # Pi writes these atomically on /settings, Ctrl+S, and `pi install`. Do not
  # force-symlink them into the read-only store: every write then fails and
  # leaves settings.json.tmp.* litter. Seed once, then let pi own the files.
  home.activation.piConfig = lib.hm.dag.entryAfter ["writeBoundary"] ''
    pi_seed() {
      target="$1"
      default="$2"
      mkdir -p "$(dirname "$target")"
      # Replace any stale home-manager store symlink with a writable copy.
      if [ -L "$target" ]; then
        rm -f "$target"
      fi
      if [ ! -e "$target" ]; then
        printf '%s\n' "$default" > "$target"
      fi
    }

    pi_seed "$HOME/.pi/agent/settings.json" ${lib.escapeShellArg piSettings}
    pi_seed "$HOME/.pi/agent/keybindings.json" ${lib.escapeShellArg piKeybindings}
  '';

  home.file.".pi/agent/extensions" = {
    source = ./extensions;
    recursive = true;
  };

  home.file.".pi/agent/extensions/pi-hashline-edit" = {
    source = piHashlineEdit;
    recursive = true;
  };

  home.skillsFlake = {
    enable = true;
    agents.pi.enable = true;
    skills = {
      inherit (inputs.skills-flake.packages.${pkgs.stdenv.hostPlatform.system}.skills.github.juliusbrussee.caveman) caveman;
      inherit (inputs.skills-flake.packages.${pkgs.stdenv.hostPlatform.system}.skills.github.openclaw.openclaw) tmux;
    };
  };
}
