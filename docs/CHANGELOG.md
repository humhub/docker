Changelog
=========

December 18, 2026
-----------------
- Enh: Set MARIADB_AUTO_UPGRADE=1 in the compose examples so the MariaDB container runs mariadb-upgrade on start after an image update

December 16, 2026
-----------------
- Enh: Use Mercure protocol 1.0 with a shared, configurable issuer and resource identifier, and require authentication for public subscriptions (humhub/humhub#8936)

November 30, 2026
-----------------
- Enh: Publish the assets and build the theme CSS on startup (`yii cache/warm`), so the first request after a new container does not wait for them (requires humhub/humhub#8815)

November 28, 2026
-----------------
- Enh: Include ffmpeg and ffprobe for video and audio files (dimensions, duration, the audio track for speech recognition); set through `HUMHUB_CONFIG__MODULES__FILE__FFPROBE_PATH` and `HUMHUB_CONFIG__MODULES__FILE__FFMPEG_PATH` (requires HumHub 1.20, humhub/humhub#8797 and humhub/humhub#8803)

November 24, 2026
-----------------
- Fix: Set X-Forwarded-Host from Host if the proxy does not send it, so URLs behind a TLS-terminating proxy no longer contain `:80` (FrankenPHP omits Host from `getallheaders()`)

November 2, 2026
----------------
- Enh: Document TLS configuration (automatic, own and self-signed certificates, internal CA) and Docker-specific reverse proxy pitfalls
- Enh: Document which client address Caddy and HumHub see per network setup and which address to trust

October 23, 2026
----------------
- Fix: Derive the healthcheck URL from SERVER_NAME so plain HTTP and custom hosts or ports report healthy; override via HUMHUB_DOCKER__HEALTHCHECK_URL
- Enh: Move default PHP settings into a built-in ini file applied to all processes; override via mounted ini file or FRANKENPHP_CONFIG

October 16, 2026
----------------
- Enh: Build against HumHub 1.20: HumHub lives in `/app` and is served from `/app/public` as shipped, without own entry scripts or links; configuration, logs, themes and uploads are moved to `/data` through environment variables (`HUMHUB_ALIASES__CONFIG`, `HUMHUB_ALIASES__LOGS`, `HUMHUB_ALIASES__THEMES`, `HUMHUB_CONFIG__COMPONENTS__FS__MOUNTS__DATA__PATH`, requires humhub/humhub#8592). Published assets stay in the container and are regenerated, so `/data/assets` is no longer used and can be deleted. File downloads are handed to the web server from `/data/uploads` directly. The example configuration files are refreshed in `/data/config` on every start
- Fix: humhub-startup.sh applies pending module migrations after module/update-all, so a module update-all did not touch no longer leaves humhub-wait-ready.sh (scheduler, workers) waiting for ever

October 12, 2026
----------------
- Enh: Add bcmath, gmp and sockets PHP extensions for modules; document how to add further extensions

October 7, 2026
---------------
- Enh: build.sh accepts PLATFORM (e.g. linux/arm64) for cross-platform local builds via QEMU

October 6, 2026
---------------
- Enh: Set OCI image labels (title, source, revision, created, HumHub core revision, immutable tag) instead of inheriting the FrankenPHP base image labels
- Enh: Expose image revision, created, tag, platform and HumHub core revision to core as HUMHUB_CONFIG__PARAMS__DOCKER__* environment variables
- Added LICENSE (AGPL-3.0-only) and declare the HumHub dual license in the image licenses label

October 5, 2026
---------------
- Fix: Enable Mercure protocol_version_compatibility 8 so the hub starts with FrankenPHP 1.13 / Mercure 1.0 (transitional until HumHub core supports Mercure 1.0 tokens)
- Fix: Give both embedded Mercure hubs the same name; Mercure 1.0 allows one unnamed hub only and pools the local transport by name, so internal publishes reach public subscribers
- Local build script derives the HumHub ref from the docker branch and accepts ref and tag arguments; removed run.sh in favour of compose.yml
- Dev compose.yml runs the locally built humhub:local image (override via HUMHUB_IMAGE) instead of building itself

October 1, 2026
---------------
- Enh: Entrypoint only fixes ownership and owner permissions, keeping group/other modes set by HumHub or the host admin

September 24, 2026
------------------
- Update CLI docs to match the HumHub admin console guide
- Rewrite migration guide based on the restore procedure

September 20, 2026
------------------
- Revert temporary FrankenPHP 1.12.4 pin, base image tracks the floating 1-php8.4 tag again (HumHub core fix humhub/humhub#8340 shipped in 1.18.5 and 1.19.0-beta.2)

August 18, 2026
---------------
- Fix: Bind the internal Mercure publish listener to IPv4 loopback only so the container starts on hosts with IPv6 disabled

July 23, 2026
-------------
- Fix: Serialize scheduler/worker readiness probe via lock to avoid concurrent cache-flush warnings on startup
- Use humhub/humhub:stable as reference image tag in docs and examples
- Use humhub:local as the local build image tag (was humhub/humhub-internal:local)

July 17, 2026
-------------
- Fix: Documented backup service using compose extends to reuse humhub image and environment
- Fix: Scheduler and worker wait for install and migrations to complete before starting (read-only check)

July 16, 2026
-------------
- Enh: Configurable access and error logging (stdout or file), see docs/logging.md

July 7, 2026
------------
- Fix: Publish live (Mercure) updates via a loopback-only plaintext HTTP endpoint instead of the public HTTPS address, avoiding intermittent "tlsv1 alert internal error" TLS handshake failures against Caddy's internal certificate

June 30, 2026
-------------
- Fix: Strip X-Accel-Redirect header from responses so it is not exposed to clients (e.g. Cloudflare)

June 16, 2026
-------------
- Added experimental linux/arm64 multiarch support to nightly develop builds via buildx

Jun 09, 2026
------------
- Better handle module migrations on core upgrades

May 28, 2026
------------
- Remove default theme from themes folder (deprecated since HumHub v1.19)
- Added APCu PHP extension to runtime image
- Added docker hub overview page

April 17, 2026
--------------
- Introduced automated docker beta builds on humhub releases

April 16, 2026
--------------
- Introduced automated docker version builds on humhub releases

April 15, 2026
--------------
- Introduced docker image tagging policy to documentation
- Added multi branch build workflow

April 13, 2026
--------------
- Added build tags to nightly builds
- Added cleanup workflow for unused docker hub images
- Rename publish workflow to publish-nightly

April 7, 2026
-------------
- Updated ci workflow to tag nightly builds as stable/experimental-nightly on humhub/humhub

March 30, 2026
--------------
- Enh: Optional optimization for temporary storage usage
- Updated backup-restore.md to include optional HUMHUB_DOCKER__BACKUP_MERGE_ARCHIVES variable

March 16, 2026
--------------
- Introduced multi service setup
- Added simple health check and env variables for service config
- Unified HUMHUB_DOCKER_* env variable naming

March 9, 2026
-------------
- Added Restore instructions to backup-restore.md
- Faulty curly bracket removed
- Optimized image size
- Introduced CHANGELOG.md
