# Readest self-hosted backend: web client, Supabase-compatible API, MinIO.
#
# Caddy fronts three names, all covered by the wildcard certificate:
#   readest.<domain>      -> web client (port 3000)
#   readest-api.<domain>  -> Kong gateway (port 8000): /auth/v1, /rest/v1, /storage/v1
#   readest-s3.<domain>   -> MinIO (port 9000): presigned object URLs
#
# The Android client's "Settings -> Server" points at readest.<domain>; it
# discovers the public runtime config from the client, and the saved custom
# server reports selfHosted=true so custom TTS and the other premium gates open.
{
  config,
  lib,
  pkgs,
  ...
}: let
  h = import ../../lib/selfhost.nix {inherit lib config;};
  inherit (h) domain;

  root = "/var/lib/readest";
  dbRoot = ./readest/db;

  readestUrl = "https://readest.${domain}";
  apiUrl = "https://readest-api.${domain}";
  s3Url = "https://readest-s3.${domain}";

  postgresPassword = config.sops.placeholder."readest-postgres-password";
  jwtSecret = config.sops.placeholder."readest-jwt-secret";
  anonKey = config.sops.placeholder."readest-anon-key";
  serviceRoleKey = config.sops.placeholder."readest-service-role-key";
  minioPassword = config.sops.placeholder."readest-minio-password";
in {
  sops.secrets = {
    "readest-postgres-password" = {};
    "readest-jwt-secret" = {};
    "readest-anon-key" = {};
    "readest-service-role-key" = {};
    "readest-minio-password" = {};
  };

  # One env file per trust boundary. The Compose .env gave every container
  # the whole file; here the web client never sees the Postgres password.
  sops.templates = let
    envFile = values:
      lib.concatStringsSep "\n" (lib.mapAttrsToList (name: value: "${name}=${value}") values)
      + "\n";
  in {
    "readest-db.env" = {
      content = envFile {
        POSTGRES_PASSWORD = postgresPassword;
        POSTGRES_HOST = "/var/run/postgresql";
        PGPORT = "5432";
        POSTGRES_PORT = "5432";
        PGPASSWORD = postgresPassword;
        PGDATABASE = "postgres";
        POSTGRES_DB = "postgres";
        JWT_SECRET = jwtSecret;
        JWT_EXP = "3600";
      };
      owner = "root";
      mode = "0400";
    };
    "readest-kong.env" = {
      content = envFile {
        SUPABASE_ANON_KEY = anonKey;
        SUPABASE_SERVICE_KEY = serviceRoleKey;
      };
      owner = "root";
      mode = "0400";
    };
    "readest-auth.env" = {
      content = envFile {
        POSTGRES_PASSWORD = postgresPassword;
        JWT_SECRET = jwtSecret;
        GOTRUE_DB_DATABASE_URL = "postgres://supabase_auth_admin:${postgresPassword}@127.0.0.1:5432/postgres";
        GOTRUE_JWT_SECRET = jwtSecret;
      };
      owner = "root";
      mode = "0400";
    };
    "readest-rest.env" = {
      content = envFile {
        POSTGRES_PASSWORD = postgresPassword;
        JWT_SECRET = jwtSecret;
        PGRST_DB_URI = "postgres://authenticator:${postgresPassword}@127.0.0.1:5432/postgres";
        PGRST_JWT_SECRET = jwtSecret;
        PGRST_APP_SETTINGS_JWT_SECRET = jwtSecret;
      };
      owner = "root";
      mode = "0400";
    };
    "readest-minio.env" = {
      content = envFile {
        MINIO_ROOT_USER = "readest";
        MINIO_ROOT_PASSWORD = minioPassword;
      };
      owner = "root";
      mode = "0400";
    };
    "readest-client.env" = {
      content = envFile {
        SUPABASE_ANON_KEY = anonKey;
        SUPABASE_ADMIN_KEY = serviceRoleKey;
        S3_ACCESS_KEY_ID = "readest";
        S3_SECRET_ACCESS_KEY = minioPassword;
      };
      owner = "root";
      mode = "0400";
    };
  };

  virtualisation.oci-containers.containers = {
    readest-db = {
      image = "supabase/postgres:15.8.1.085";
      extraOptions = ["--network=host"];
      environmentFiles = [config.sops.templates."readest-db.env".path];
      volumes = [
        "${dbRoot}/roles.sql:/docker-entrypoint-initdb.d/init-scripts/99-roles.sql:ro"
        "${dbRoot}/jwt.sql:/docker-entrypoint-initdb.d/init-scripts/99-jwt.sql:ro"
        "${dbRoot}/init/schema.sql:/docker-entrypoint-initdb.d/init-scripts/100-schema.sql:ro"
        "${dbRoot}/migrations:/readest-migrations:ro"
        "${dbRoot}/apply-migrations.sh:/docker-entrypoint-initdb.d/zz-readest-migrations.sh:ro"
        "${root}/db:/var/lib/postgresql/data"
      ];
      cmd = [
        "postgres"
        "-c"
        "config_file=/etc/postgresql/postgresql.conf"
        "-c"
        "log_min_messages=fatal"
      ];
    };

    readest-kong = {
      image = "kong:2.8.1";
      extraOptions = ["--network=host"];
      volumes = ["${./readest/api/kong.yml}:/home/kong/temp.yml:ro"];
      environment = {
        KONG_DATABASE = "off";
        KONG_DECLARATIVE_CONFIG = "/home/kong/kong.yml";
        KONG_DNS_ORDER = "LAST,A,CNAME";
        KONG_PLUGINS = "request-transformer,cors,key-auth,acl,basic-auth";
      };
      environmentFiles = [config.sops.templates."readest-kong.env".path];
      entrypoint = "/bin/bash";
      # Same substitution step as the upstream Compose entrypoint: the
      # declarative config references $SUPABASE_ANON_KEY and
      # $SUPABASE_SERVICE_KEY, which Kong does not read from the environment.
      cmd = [
        "-c"
        "eval \"echo \\\"$(cat ~/temp.yml)\\\"\" > ~/kong.yml && /docker-entrypoint.sh kong docker-start"
      ];
      dependsOn = ["readest-db"];
    };

    readest-auth = {
      image = "supabase/gotrue:v2.185.0";
      extraOptions = ["--network=host"];
      environmentFiles = [config.sops.templates."readest-auth.env".path];
      environment = {
        GOTRUE_API_HOST = "127.0.0.1";
        GOTRUE_API_PORT = "9999";
        API_EXTERNAL_URL = "${apiUrl}/auth/v1";
        GOTRUE_SITE_URL = readestUrl;
        GOTRUE_URI_ALLOW_LIST = "${readestUrl}/**,${apiUrl}/**";
        GOTRUE_DB_DRIVER = "postgres";
        GOTRUE_DISABLE_SIGNUP = "false";
        GOTRUE_JWT_ADMIN_ROLES = "service_role";
        GOTRUE_JWT_AUD = "authenticated";
        GOTRUE_JWT_DEFAULT_GROUP_NAME = "authenticated";
        GOTRUE_JWT_EXP = "3600";
        GOTRUE_EXTERNAL_EMAIL_ENABLED = "true";
        GOTRUE_EXTERNAL_ANONYMOUS_USERS_ENABLED = "false";
        GOTRUE_MAILER_AUTOCONFIRM = "true";
        GOTRUE_SMTP_HOST = "";
        GOTRUE_SMTP_PORT = "587";
        GOTRUE_SMTP_USER = "";
        GOTRUE_SMTP_PASS = "";
        GOTRUE_SMTP_ADMIN_EMAIL = "admin@${domain}";
        GOTRUE_SMTP_SENDER_NAME = "Readest";
      };
      dependsOn = ["readest-db"];
    };

    readest-rest = {
      image = "postgrest/postgrest:v14.3";
      extraOptions = ["--network=host"];
      environmentFiles = [config.sops.templates."readest-rest.env".path];
      environment = {
        PGRST_DB_SCHEMAS = "public,graphql_public";
        PGRST_DB_ANON_ROLE = "anon";
        PGRST_DB_USE_LEGACY_GUCS = "false";
        PGRST_SERVER_HOST = "127.0.0.1";
        PGRST_SERVER_PORT = "3011";
        PGRST_APP_SETTINGS_JWT_EXP = "3600";
      };
      cmd = ["postgrest"];
      dependsOn = ["readest-db"];
    };

    readest-minio = {
      image = "docker.io/pgsty/silo:RELEASE.2026-10-26T00-00-00Z";
      extraOptions = ["--network=host"];
      volumes = ["${root}/minio:/data"];
      environmentFiles = [config.sops.templates."readest-minio.env".path];
      cmd = ["server" "--address" "127.0.0.1:9000" "--console-address" "127.0.0.1:9001" "/data"];
    };

    # One-shot bucket creation. The loop covers MinIO still initialising when
    # this container starts; `mc mb` is idempotent.
    readest-minio-setup = {
      image = "docker.io/pgsty/silo:RELEASE.2026-10-26T00-00-00Z";
      extraOptions = ["--network=host"];
      environmentFiles = [config.sops.templates."readest-minio.env".path];
      entrypoint = "/bin/sh";
      cmd = [
        "-c"
        "until mc alias set myminio http://127.0.0.1:9000 \"$MINIO_ROOT_USER\" \"$MINIO_ROOT_PASSWORD\"; do sleep 2; done; exec mc mb --ignore-existing myminio/readest-files"
      ];
      dependsOn = ["readest-minio"];
    };

    readest-client = {
      image = "ghcr.io/readest/readest:0.12.20";
      pull = "missing";
      extraOptions = ["--network=host"];
      environmentFiles = [config.sops.templates."readest-client.env".path];
      environment = {
        SUPABASE_URL = "http://127.0.0.1:8000";
        PORT = "3000";
        NODE_OPTIONS = "--max-http-header-size=4194304";
        HOSTNAME = "127.0.0.2";
        SUPABASE_PUBLIC_URL = apiUrl;
        API_BASE_URL = readestUrl;
        S3_ENDPOINT = "http://127.0.0.1:9000";
        S3_PUBLIC_ENDPOINT = s3Url;
        S3_REGION = "us-east-1";
        S3_BUCKET_NAME = "readest-files";
        OBJECT_STORAGE_TYPE = "s3";
        SELF_HOSTED = "true";
        READEST_TRUSTED_PRIVATE_HOSTS = "";
        STORAGE_FIXED_QUOTA = "1073741824";
        TRANSLATION_FIXED_QUOTA = "50000";
        FONT_BASE_URL = "";
      };
      dependsOn = [
        "readest-kong"
        "readest-minio"
      ];
    };
  };

  # The API and S3 vhosts are declared in metadata.nix as my.services entries
  # so caddy.nix generates them alongside the web client.

  systemd.services = {
    # `mc mb` exits 0 on success; keep the setup container from
    # restarting forever after it finishes.
    "docker-readest-minio-setup".serviceConfig.Restart = lib.mkForce "on-failure";

    # The rendered env files keep the same path when a secret changes,
    # so systemd would otherwise keep the old values forever.
    "docker-readest-db".restartTriggers = [config.sops.templates."readest-db.env".path];
    "docker-readest-kong".restartTriggers = [config.sops.templates."readest-kong.env".path];
    "docker-readest-auth".restartTriggers = [config.sops.templates."readest-auth.env".path];
    "docker-readest-rest".restartTriggers = [config.sops.templates."readest-rest.env".path];
    "docker-readest-minio".restartTriggers = [config.sops.templates."readest-minio.env".path];
    "docker-readest-client".restartTriggers = [config.sops.templates."readest-client.env".path];
    "docker-readest-auth".startLimitIntervalSec = 0;
    "docker-readest-client".startLimitIntervalSec = 0;
  };

  systemd.tmpfiles.rules = [
    "d ${root} 0755 root root -"
    # supabase/postgres runs as UID/GID 105:106 inside the image; tmpfiles
    # must not reset the data dir to root:root on boot.
    "d ${root}/db 0700 105 106 -"
    "d ${root}/minio 0755 root root -"
  ];
}
