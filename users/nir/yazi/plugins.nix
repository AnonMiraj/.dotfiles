{
  config,
  pkgs,
  lib,
  ...
}: let
  inherit (pkgs) yaziPlugins fetchFromGitHub runCommand;

  fromYaziPlugins = name:
    runCommand name
    {
      src = fetchFromGitHub {
        owner = "AminurAlam";
        repo = "yazi-plugins";
        rev = "aebeaa7eec76f7a22e1218b5c4841ab87acd56da";
        hash = "sha256-iPe0BlQSY9/qnklwL2WyaDh2jCCIDEUREXI9l3h6IAQ=";
      };
    }
    ''
      cp -r $src/${name}.yazi $out
    '';

  fetchPlugin = {
    pname,
    owner,
    repo,
    rev,
    hash,
  }:
    runCommand pname
    {
      src = fetchFromGitHub {
        inherit owner repo rev;
        hash = hash;
      };
    }
    ''
      cp -r $src $out
    '';
in {
  programs.yazi.plugins = {
    chmod = yaziPlugins.chmod;
    ouch = yaziPlugins.ouch;
    piper = yaziPlugins.piper;
    "rich-preview" = yaziPlugins."rich-preview";
    "vcs-files" = yaziPlugins."vcs-files";
    "smart-enter" = yaziPlugins.smart-enter;
    "smart-paste" = yaziPlugins.smart-paste;
    # Plugins with setup calls
    git = {
      package = yaziPlugins.git;
      setup = true;
      settings = {
        order = 1500;
      };
    };
    recycle-bin = {
      package = yaziPlugins.recycle-bin;
      setup = true;
    };
    sshfs = {
      package = yaziPlugins.sshfs;
      setup = true;
    };

    spot = {
      package = fromYaziPlugins "spot";
      setup = true;
      settings = {
        metadata_section = {
          enable = true;
          hash_cmd = "xxhsum";
          hash_filesize_limit = 150;
          relative_time = true;
          time_format = "%Y-%m-%d %H:%M";
          show_compression = true;
        };
        plugins_section = {
          enable = true;
        };
        style = {
          color = {
            metadata = true;
            title = "green";
            key = "reset";
            value = "blue";
            selected = "blue";
          };
          size = {
            auto_resize = false;
            height = 20;
            width = 60;
          };
          max_key_length = 15;
        };
      };
    };
    "spot-video" = {
      package = fromYaziPlugins "spot-video";
    };
    "spot-image" = {
      package = fromYaziPlugins "spot-image";
    };
    "preview-typst" = {
      package = fromYaziPlugins "preview-typst";
    };
    "preview-git" = {
      package = fromYaziPlugins "preview-git";
    };
    "preview-epub" = {
      package = fromYaziPlugins "preview-epub";
    };
    "fchar" = {
      package = fromYaziPlugins "fchar";
    };

    "pref-by-location" = {
      package = fetchPlugin {
        pname = "pref-by-location";
        owner = "boydaihungst";
        repo = "pref-by-location.yazi";
        rev = "919b2d0f23c61943dce74b38f23af75fde3f4828";
        hash = "sha256-RxwX8UH025AsN5NlcPyJ8neake40F7iRRC/zeL0AD9k=";
      };
      setup = true;
      settings = {
        prefs = [
          {
            location = ".*/Downloads";
            sort = lib.generators.mkLuaInline ''{ "btime", reverse = true, dir_first = true }'';
            linemode = "btime";
          }
          {
            location = "${config.home.homeDirectory}/YouTube";
            sort = lib.generators.mkLuaInline ''{ "btime", reverse = true, dir_first = true }'';
            linemode = "btime";
          }
          {
            location = "/media.*";
            sort = lib.generators.mkLuaInline ''{ "btime", reverse = true, dir_first = true }'';
            linemode = "btime";
          }
        ];
      };
    };

    "what-size" = {
      package = fetchPlugin {
        pname = "what-size";
        owner = "pirafrank";
        repo = "what-size.yazi";
        rev = "1cb456f8c428a393a65708b45b8c56404d52f326";
        hash = "sha256-lhanC44L4haM7cgqCOhfxk0Rpi/FueBgIdXDiXuzevc=";
      };
    };

    "duck-radar" = {
      package = fetchPlugin {
        pname = "duck-radar";
        owner = "nsavvide";
        repo = "duck-radar.yazi";
        rev = "92d21c1973c819d8903b2566632d22b5e6ec55eb";
        hash = "sha256-P1Uz6PVZMRXzC+nkXsD/7pge0YPfsG8DJ1nVRpG62j8=";
      };
    };

    ucp = {
      package = fetchPlugin {
        pname = "ucp";
        owner = "simla33";
        repo = "ucp.yazi";
        rev = "c2e676b9afb68b782243b31b7c9fb2577567fbd8";
        hash = "sha256-lB5qevKZCAORwM2HUU/yQO3udVAOe3CcjbQuYV4c/f4=";
      };
    };

    "fs-usage" = {
      package = fetchPlugin {
        pname = "fs-usage";
        owner = "walldmtd";
        repo = "fs-usage.yazi";
        rev = "1b420837c66499d5745fb2ea9d06b13e91f2ca3f";
        hash = "sha256-Y33Qi0jQjvNfvbP+6lqTP4f94Wzy8RQJjlMfCoHNM9Y=";
      };
      setup = true;
    };

    "fuzzy-search" = {
      # Upstream zoxide parser uses `$NF`, which truncates any path containing
      # spaces to its last word. The patch splits the score off `$0` instead.
      package =
        runCommand "fuzzy-search" {
          src = fetchFromGitHub {
            owner = "onelocked";
            repo = "fuzzy-search.yazi";
            rev = "7be2437b45be1da9b3be0ed2f244709c9b9be242";
            hash = "sha256-vW6o5vbYXr++cFAcyvl7E2tYHQMV5lGK2rEOG5iiRPg=";
          };
          nativeBuildInputs = [pkgs.patch];
        } ''
          cp -r $src $out
          chmod -R u+w $out
          patch -p1 -d $out < ${./fuzzy-search-zoxide.patch}
        '';
    };

    fr = {
      package = fetchPlugin {
        pname = "fr";
        owner = "lpnh";
        repo = "fr.yazi";
        rev = "aa88cd4d4345c07345275291c1a236343f834c86";
        hash = "sha256-3D1mIQpEDik0ppPQo+/NIhCxEu/XEnJMJ0HiAFxlOE4=";
      };
    };

    "parent-arrow" = {
      package = fetchPlugin {
        pname = "parent-arrow";
        owner = "moxuze";
        repo = "parent-arrow.yazi";
        rev = "1fdb8b491321597c01327505bff46c9bd5bd7044";
        hash = "sha256-AjdUCgWkq6zQ/23qGKLKuCCgM3S6IL1CsS1ZhQWesWo=";
      };
    };
  };
}
