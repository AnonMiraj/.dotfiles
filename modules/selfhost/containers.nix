# Docker containers for the desktop host.
{
  config,
  lib,
  pkgs,
  ...
}: let
  kokoroPort = config.my.services.kokoro.port;
  memePort = config.my.services.meme-search.port;
  domain = config.my.lan.domain;

  # Data lives on the host, not in the ~/meme-search checkout: the stack is a
  # NixOS service now, so its state must survive a `git pull` there.
  memeRoot = "/var/lib/meme-search";
  # Read-only window onto the phone meme library.
  memeLibrary = "/home/nir/BACKUP_IMPORTRANT_DONTDELETE!/S23_2026-09-23/DCIM";

  # Upstream bug in ImageCoresHelper#absolute_image_path: it keeps only the
  # last segment of the ImagePath name (`split("/")[-1]`), so a nested name
  # like `phone/Download` is served as /memes/Download/... and every image
  # 404s. Flat names such as `example_memes_1` hide it, which is why the
  # shipped examples work. Mount a corrected helper over the image's copy.
  # Only the web app renders URLs; the worker and generator read the files
  # off disk via source_file_path and are unaffected.
  patchedImageHelper = pkgs.writeText "image_cores_helper.rb" ''
    module ImageCoresHelper
      def absolute_image_path(image_core)
        image_path = image_core.image_path.name
        image_name = image_core.name
        full_path = "/memes/" + image_path + "/" + image_name
        # Ruby interpolation, not Nix: an indented Nix string leaves the
        # hash-brace form alone, so this needs no escaping.
        absolute_path = "#{request.protocol}#{request.host_with_port}/#{full_path}"
        return absolute_path, image_name
      end
    end
  '';

  # Two more upstream defaults are English-only. Both are corrected by
  # mounting a file over the image rather than forking the whole app.
  #
  # 1. model_setup.rb pins all-MiniLM-L6-v2, which has no Arabic at all.
  #    paraphrase-multilingual-MiniLM-L12-v2 is also 384-dim, so it drops
  #    into the existing vector(384) column with no migration. Measured on
  #    two Arabic phrasings of the same meme: 0.85 cosine, versus 0.12 for
  #    unrelated text.
  multilingualModelSetup = pkgs.writeText "model_setup.rb" ''
    require "informers"

    $embedding_model = Informers.pipeline(
      "embedding",
      "sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2"
    )
  '';

  # 2. ImageCore#clean_word keeps only [a-z0-9,.!?'], so chunk_text built
  #    embedding snippets with every Arabic character deleted. Redefined from
  #    an initializer instead of shipping a fork of the model file.
  #    \p{L} and \p{N} keep letters and digits in any script.
  arabicTokenInitializer = pkgs.writeText "arabic_tokens.rb" ''
    Rails.application.config.to_prepare do
      ImageCore.class_eval do
        private

        def clean_word(text)
          text.downcase.strip.gsub(/[^\p{L}\p{N},.!?']/, " ").gsub(/\s+/, " ")
        end
      end
    end
  '';

  # 3. The OpenAI provider's prompt is English-only and its 160-token cap is
  #    too small once the model also has to transcribe Arabic. Constants are
  #    replaced from an initializer so the provider file itself is untouched.
  #    The prompt asks for the text verbatim and for Arabic output, which is
  #    what makes the meme searchable in the language it was written in.
  arabicDescriptionPrompt = pkgs.writeText "arabic_prompt.rb" ''
    Rails.application.config.to_prepare do
      # NOTE: the class is OpenaiProvider, not OpenAiProvider. Getting this
      # wrong raises at boot and takes the whole app down with a 502.
      ImageDescriptionProviders::OpenaiProvider.class_eval do
        remove_const(:PROMPT)
        const_set(
          :PROMPT,
          "Describe this meme for semantic search. First transcribe every " \
          "visible word verbatim in its original script. Then describe the " \
          "objects, people, setting, and the joke or sentiment. If any text " \
          "is Arabic, write the whole description in Arabic as well as " \
          "English. Be concise."
        )
        remove_const(:MAX_COMPLETION_TOKENS)
        const_set(:MAX_COMPLETION_TOKENS, 400)
      end
    end
  '';

  # Upstream compose gave this stack a user-defined network, which is the only
  # place Docker's embedded DNS resolves container names. Recreate it by hand
  # and attach every container to it, or the app cannot find `meme-search-db`.
  memeNetwork = "meme-search";
  memeContainerNames = [
    "meme-search-db"
    "meme_search"
    "meme_search_jobs"
    "image_to_text_generator"
  ];
in {
  virtualisation.oci-containers = {
    backend = "docker";
    containers = {
      kokoro = {
        # Pinned, not `:latest`: Docker keeps serving a cached tag until it is
        # told to re-pull, and the auto-unload below only exists from v0.8.2 on.
        # The cached `:latest` here was v0.2.4 from June 2025, so the model sat
        # in VRAM forever and the container never released it.
        image = "ghcr.io/remsky/kokoro-fastapi-gpu:v0.9.0";
        # Loopback only: Caddy reaches it, nothing else, so 8880 needs no
        # firewall hole.
        ports = ["127.0.0.1:${toString kokoroPort}:8880"];
        extraOptions = [
          "--device=nvidia.com/gpu=all"
        ];
        # Kokoro releases the model from VRAM itself after this many idle seconds
        # and reloads it lazily on the next inference request (torch.cuda
        # empty_cache included), so the container can stay up without holding the
        # ~1 GiB. The idle clock only counts inference, and nothing probes the
        # health endpoint on a timer any more, so VRAM is released on idle.
        environment = {
          MODEL_AUTO_UNLOAD_TIMEOUT_SECONDS = "900";
        };
      };

      # The EPUB -> audiobook UI used to be p0n1's Gradio container here. It was
      # replaced by the `audiobook-maker` systemd service (see
      # modules/selfhost/audiobook-maker.nix), which drives Kokoro directly and
      # writes finished .m4b files into the Audiobookshelf library layout.

      # Shelfarr was tried here and removed: its library-folder templates did
      # not land the downloaded books in a shape Audiobookshelf could read as
      # series, and hand-organising the folders turned out to be simpler than
      # teaching a request manager the naming rules. State lived in
      # /var/lib/shelfarr.

      flaresolverr = {
        image = "ghcr.io/flaresolverr/flaresolverr:latest";
        ports = ["8191:8191"];
      };

      # ── meme-search ───────────────────────────────────────────────────
      # Four containers mirroring upstream docker-compose.yml. Postgres and
      # the generator are unpublished; only the Rails app is reachable, on
      # loopback, and Caddy fronts it.
      meme-search-db = {
        image = "pgvector/pgvector:pg17";
        networks = [memeNetwork];
        volumes = ["${memeRoot}/db:/var/lib/postgresql/data"];
        environment = {
          POSTGRES_DB = "meme_search";
          POSTGRES_USER = "postgres";
          POSTGRES_PASSWORD = "postgres";
        };
      };

      meme_search = {
        image = "ghcr.io/neonwatty/meme_search:latest";
        dependsOn = ["meme-search-db"];
        networks = [memeNetwork];
        ports = ["127.0.0.1:${toString memePort}:3000"];
        volumes = [
          "${memeRoot}/direct-uploads:/rails/public/memes/direct-uploads"
          "${memeLibrary}:/rails/public/memes/phone:ro"
          "${patchedImageHelper}:/rails/app/helpers/image_cores_helper.rb:ro"
          # Persist the embedding model. Without this the 470 MB download
          # lives in the container layer and is repeated on every recreate.
          "${memeRoot}/embedding-cache:/home/rails/.cache"
          "${multilingualModelSetup}:/rails/config/initializers/model_setup.rb:ro"
          "${arabicTokenInitializer}:/rails/config/initializers/arabic_tokens.rb:ro"
          "${arabicDescriptionPrompt}:/rails/config/initializers/arabic_prompt.rb:ro"
        ];
        # ollama runs on the host, not in this compose network.
        extraOptions = ["--add-host=host.docker.internal:host-gateway"];
        environment = {
          DATABASE_URL = "postgres://postgres:postgres@meme-search-db:5432/meme_search";
          IMAGE_DESCRIPTION_PROVIDER = "openai";
          # Ollama speaks the OpenAI chat-completions API. The key is
          # required by the provider's validation and ignored by ollama.
          OPENAI_API_BASE_URL = "http://host.docker.internal:11434/v1";
          OPENAI_VISION_MODEL = "gemma3:4b";
          OPENAI_API_KEY = "ollama";
          # Rails rejects unrecognised Host headers (DNS-rebinding guard) and
          # Caddy forwards the public hostname verbatim, so without this the
          # vhost 403s even though the container is healthy.
          MEME_SEARCH_ALLOWED_HOSTS = "memes.${domain}";
        };
      };

      meme_search_jobs = {
        image = "ghcr.io/neonwatty/meme_search:latest";
        cmd = ["./bin/jobs"];
        dependsOn = ["meme-search-db"];
        networks = [memeNetwork];
        volumes = [
          "${memeRoot}/direct-uploads:/rails/public/memes/direct-uploads"
          "${memeLibrary}:/rails/public/memes/phone:ro"
        ];
        environment = {
          DATABASE_URL = "postgres://postgres:postgres@meme-search-db:5432/meme_search";
          IMAGE_DESCRIPTION_PROVIDER = "openai";
          # GenerateImageDescriptionJob runs here, and the provider reads the
          # base URL, model and key from the environment at execution time.
          OPENAI_API_BASE_URL = "http://host.docker.internal:11434/v1";
          OPENAI_VISION_MODEL = "gemma3:4b";
          OPENAI_API_KEY = "ollama";
        };
      };

      image_to_text_generator = {
        image = "ghcr.io/neonwatty/image_to_text_generator:latest";
        networks = [memeNetwork];
        # Descriptions now come from ollama, so this container is not part of
        # the running stack. It is kept declared (rather than deleted) so
        # switching IMAGE_DESCRIPTION_PROVIDER back to `local` is a one-line
        # change. Stopping it also frees the ~2.4 GB of VRAM that the ollama
        # vision model needs on a 4 GB card.
        autoStart = false;
        # CDI, not the deprecated `driver: nvidia` form: this host enables
        # hardware.nvidia-container-toolkit, which ships CDI and no legacy
        # nvidia runtime. Same mechanism kokoro uses.
        extraOptions = ["--device=nvidia.com/gpu=all"];
        volumes = [
          "${memeRoot}/direct-uploads:/app/public/memes/direct-uploads"
          "${memeLibrary}:/app/public/memes/phone:ro"
          "${memeRoot}/generator-db:/app/db"
          "${memeRoot}/models:/root/.cache/huggingface"
        ];
        environment = {
          APP_PORT = toString memePort;
          GEN_URL = "http://meme_search:3000";
        };
      };
    };
  };

  # Bind-mount sources must exist before Docker creates them as root.
  systemd.tmpfiles.rules = [
    "d ${memeRoot} 0755 1000 1000 -"
    "d ${memeRoot}/direct-uploads 0755 1000 1000 -"
    "d ${memeRoot}/embedding-cache 0755 1000 1000 -"
    "d ${memeRoot}/generator-db 0755 1000 1000 -"
    "d ${memeRoot}/models 0755 1000 1000 -"
    "d ${memeRoot}/db 0700 - - -"
  ];

  # oci-containers only orders on docker.service, so wire the network in by
  # hand for every container in the stack.
  systemd.services =
    {
      meme-search-network = {
        description = "Create the docker network for the meme-search stack";
        after = ["docker.service" "docker.socket"];
        requires = ["docker.service"];
        before = map (n: "docker-${n}.service") memeContainerNames;
        wantedBy = ["multi-user.target"];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          ${config.virtualisation.docker.package}/bin/docker network inspect ${memeNetwork} >/dev/null 2>&1 \
            || ${config.virtualisation.docker.package}/bin/docker network create ${memeNetwork}
        '';
      };
    }
    // lib.genAttrs (map (n: "docker-${n}") memeContainerNames) (_: {
      after = ["meme-search-network.service"];
      requires = ["meme-search-network.service"];
    });
}
