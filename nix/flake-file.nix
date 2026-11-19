{inputs, ...}: {
  flake-file = {
    # Flake-level substituters. This is the counterpart of ./cachix.nix, which
    # sets the same caches as *system* `nix.settings` so the running daemon uses
    # them even without `accept-flake-config` (only almiraj sets that). Both are
    # load-bearing: this list covers evaluation/first build, cachix.nix covers
    # the switched system. Keep the two in sync when adding a cache.
    nixConfig = {
      substituters = [
        "https://cache.nixos.org"
        "https://nix-community.cachix.org"
        "https://cache.nixos-cuda.org"
        "https://catppuccin.cachix.org"
        "https://cache.lix.systems"
        "https://yazi.cachix.org"
        "https://vicinae.cachix.org"
        "https://nvf.cachix.org"
        "https://noctalia.cachix.org"
        "https://gang-of-beads.cachix.org"
      ];
      trusted-public-keys = [
        "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
        "cache.lix.systems:aBnZUw8zA7H35Cz2RyKFVs3H4PlGTLawyY5KRbvJR8o="
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
        "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
        "catppuccin.cachix.org-1:noG/4HkbhJb+lUAdKrph6LaozJvAeEEZj4N732IysmU="
        "yazi.cachix.org-1:Dcdz63NZKfvUCbDGngQDAZq6kOroIrFoyO064uvLh8k="
        "vicinae.cachix.org-1:1kDrfienkGHPYbkpNj1mWTr7Fm1+zcenzgTizIcI3oc="
        "nvf.cachix.org-1:7D+YxLvO0ZtsY+MKZwq9JngtftxPtk+WXoHI5q7uO0Y="
        "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
        "gang-of-beads.cachix.org-1:oeKLfGX21CJJ8AUAhGoesrIy2i8vlXCEn6yT4x1hqX0="
      ];
    };
    outputs =
      # nix
      ''
        inputs:
        inputs.flake-parts.lib.mkFlake { inherit inputs; } (
          (inputs.import-tree.filterNot (
            path:
            builtins.any (suffix: inputs.nixpkgs.lib.hasSuffix suffix path) [
              "npins/default.nix"
              "hardware-configuration.nix"
            ]
          ))
            ./nix
        )
      '';
    inputs = {
      nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

      flake-parts = {
        url = "github:hercules-ci/flake-parts";
        inputs.nixpkgs-lib.follows = "nixpkgs";
      };
      flake-file.url = "github:vic/flake-file";
      flake-aspects.url = "github:vic/flake-aspects";
      import-tree.url = "github:vic/import-tree";

      treefmt-nix = {
        url = "github:numtide/treefmt-nix";
        inputs.nixpkgs.follows = "nixpkgs";
      };

      flint = {
        url = "github:NotAShelf/flint";
        inputs.nixpkgs.follows = "nixpkgs";
      };

      home-manager = {
        url = "github:nix-community/home-manager";
        inputs.nixpkgs.follows = "nixpkgs";
      };

      noctalia = {
        url = "git+https://github.com/noctalia-dev/noctalia-shell";
        inputs.nixpkgs.follows = "nixpkgs";
      };

      vicinae = {
        url = "github:vicinaehq/vicinae";
        inputs.nixpkgs.follows = "nixpkgs";
      };

      vicinae-extensions = {
        url = "git+https://github.com/vicinaehq/extensions.git";
        inputs.nixpkgs.follows = "nixpkgs";
      };

      awww = {
        url = "git+https://codeberg.org/LGFae/awww.git";
        inputs.nixpkgs.follows = "nixpkgs";
      };

      zen-browser = {
        url = "github:0xc000022070/zen-browser-flake";
        inputs.nixpkgs.follows = "nixpkgs";
      };

      paseo = {
        url = "github:getpaseo/paseo/c5442ef0a24af06d32b35a21f7ac8d257917f8dd";
        inputs.nixpkgs.follows = "nixpkgs";
      };

      # PI WEB (Gang-of-Beads) — pi sessions in a browser, kept alive by its
      # own session daemon. Deliberately does not follow our nixpkgs: the
      # package built against its own nixpkgs (nixos-26.05) is what
      # gang-of-beads.cachix.org holds, so following would force a local build
      # of the node-pty native module.
      pi-web = {
        url = "github:Gang-of-Beads/pi-web/v2.202609.28";
      };
      llm-agents = {
        url = "github:numtide/llm-agents.nix";
        inputs = {
          nixpkgs.follows = "nixpkgs";
          treefmt-nix.follows = "treefmt-nix";
          flake-parts.follows = "flake-parts";
        };
      };

      skills-flake = {
        url = "github:bitbloxhub/skills-flake";
        inputs = {
          flake-file.follows = "flake-file";
          treefmt-nix.follows = "treefmt-nix";
          flake-parts.follows = "flake-parts";
          import-tree.follows = "import-tree";
          nixpkgs.follows = "nixpkgs";
          flint.follows = "flint";
          make-shell.follows = "make-shell";
        };
      };

      make-shell = {
        url = "github:nicknovitski/make-shell";
        inputs.flake-compat.follows = "";
      };

      nvf = {
        url = "github:notashelf/nvf";
        inputs.nixpkgs.follows = "nixpkgs";
      };

      sops-nix = {
        url = "github:Mic92/sops-nix";
        inputs.nixpkgs.follows = "nixpkgs";
      };
      disko = {
        url = "github:nix-community/disko";
        inputs.nixpkgs.follows = "nixpkgs";
      };

      jellyfin-vicinae = {
        url = "github:AnonMiraj/Jellyfin-vicinae";
        flake = false;
      };

      fconv-nvim = {
        url = "github:AnonMiraj/fconv.nvim";
        flake = false;
      };

      antigravity-nix = {
        url = "github:jacopone/antigravity-nix";
        inputs.nixpkgs.follows = "nixpkgs";
      };

      tanin = {
        url = "github:AnonMiraj/Tanin";
        inputs.nixpkgs.follows = "nixpkgs";
      };

      # Private app repo (not a flake), built by pkgs/cashflow. Fetched over
      # ssh: this desktop uses its normal key, while CI and the VPS use the
      # read-only automation key from secrets (see nix/hosts/*/default.nix).
      cashflow = {
        url = "git+ssh://git@github.com/MooSayed1/Cash-Flow.git";
        flake = false;
      };
    };
  };

  systems = [
    "x86_64-linux"
  ];

  imports = [
    inputs.flake-file.flakeModules.default
    inputs.flake-file.flakeModules.import-tree
    inputs.flake-parts.flakeModules.modules
    inputs.flake-aspects.flakeModule
  ];
}
