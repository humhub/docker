# Multiarch (amd64 + arm64) Rollout

Working notes for adding `linux/arm64` support to the HumHub Docker image.

## Insights

- Both base images already ship arm64 variants: `debian:bookworm` and `dunglas/frankenphp:1-php8.4`. No image swaps needed.
- Plain `docker build` cannot produce multi-arch manifests — `docker buildx` via `docker/build-push-action@v6` is required.
- Three files change; dispatcher workflows (`*-dispatcher.yml`) need no changes:
  - `image/Dockerfile` — add `--platform=$BUILDPLATFORM` to the **builder** stage only (runtime stage stays unpinned) so asset compilation runs natively instead of under QEMU.
  - `.github/workflows/docker-publish-nightly.yml`
  - `.github/workflows/docker-publish-release.yml`
- Branch-name gating is **not** rotation-proof: a gate keyed on `develop`/`main` is evaluated at runtime by branch name, but code rotates while the names stay put. Nightly and release builds are therefore gated by the **HumHub version** (arm64 from 1.20 on).
- **Automated (cron) nightly runs from `main`.** The cron dispatcher fires from the default branch and calls the inner workflow via a local `uses: ./...` ref, so GitHub resolves the **workflow steps from `main`**, regardless of the matrix `ref`. Only the **build context** (`Dockerfile`, `image/*`) is checked out from the `ref` input. Therefore develop-only changes to the workflow *steps* do **not** affect the automated nightly until rotation carries them to main. The arm64 *image* for older version lines stays off via the gate either way.
- **Rolling channel tags must not be moved by partial builds.** The rolling tag (`experimental-nightly`) and the immutable `…-<ts>-<sha>` tag are pushed on every run. A manual run that narrows the platform set (amd64-only or arm64-only) would otherwise overwrite the shared `experimental-nightly` with a single-arch image — breaking `docker pull` for the other arch. Guard: only push the rolling tag when the resolved platform set equals the ref's **canonical** set (develop → both); narrowed manual runs publish the immutable tag only.
- **Pre-rotation, multiarch `experimental-nightly` is not durable.** Cron (main's pre-buildx, amd64-only workflow) re-points `experimental-nightly` to amd64 every night. A manual full build makes it multiarch only until the next cron run. Accepted for now; becomes durable at rotation when the buildx workflow reaches main.
- **Provenance attestations are switched off in both publish workflows.** By default buildx attaches one to every image; it shows on Docker Hub as an extra `unknown/unknown` image next to the real one (~81 kB with `docker/build-push-action@v6`, ~2 kB with plain `docker build`). The nightly workflow sets `provenance: false`, the release workflow sets `BUILDX_NO_DEFAULT_ATTESTATIONS: 1` on its `docker build` step. Images built before that keep their entry until they are rebuilt.

## Branch rotation (at v1.20 release)

The v1.19 rotation is done: `main` is the 1.19 line, `develop` the 1.20 line, `v1.18` is frozen. arm64 goes live for releases with HumHub 1.20, so the next rotation is the relevant one:

```
current main/master  ->  v1.19        (frozen maintenance, amd64-only forever)
current develop      ->  new main     (1.20 stable)
new develop          <-  cut from new main
```

Constraints:
- Release images of 1.19.x and older must stay amd64-only. They keep using `docker-publish-release.yml`; the multiarch release workflow (Step 2) refuses them.
- arm64 work must **survive** rotation: landing on `develop` propagates to both new branches.
- The nightly gate is keyed on the core version (Step 1c), so `stable-nightly` becomes multiarch by itself as soon as core `master` is 1.20.

## Steps from now until final rotation

1. **Branch** — `enh/docker-multiarch-arm64` off `develop`. PR targets `develop` only; never merge to current `main`. (done — merged via PR #12)
2. **Step 1 — nightly, develop-only** (done — merged via PR #12)
   - Convert `docker-publish-nightly.yml` to buildx (`setup-qemu-action`, `setup-buildx-action`, `build-push-action@v6`).
   - Add `--platform=$BUILDPLATFORM` to the builder stage in `image/Dockerfile`.
   - Add a `workflow_dispatch` input `platforms` (choice: `linux/amd64`, `linux/amd64,linux/arm64`, `linux/arm64`; default both) so a manual run can pick architecture explicitly — including an isolated **arm64-only** smoke test.
   - In `resolve`: use `inputs.platforms` when set (manual dispatch); otherwise fall back to the ref gate — `develop` → `linux/amd64,linux/arm64`, all other refs → `linux/amd64`. So `experimental-nightly` is multiarch and every other nightly stays amd64-only.
3. **Validate (Option A — no change to current main)** — automated cron nightly runs `main`'s workflow copy, so validate via **manual dispatch from the develop branch**, which runs develop's copy:
   ```
   gh workflow run docker-publish-nightly.yml --ref develop
   # or select a specific platform set in the Actions UI via the `platforms` input
   ```
   Then pull `humhub/humhub:experimental-nightly` on ARM hardware; confirm build + boot. Current `main` is untouched; automated multiarch nightly switches on for free at rotation (develop → new main).
4. **Step 1a — rolling-tag guard + provenance** (follow-up fix to Step 1)
   - In `resolve`, compute the ref's `CANONICAL` platform set and a `push_rolling` flag (`true` only when the resolved platforms equal `CANONICAL`).
   - In the build step, always push the immutable `…-<ts>-<sha>` tag; push the rolling `experimental-nightly` tag only when `push_rolling == 'true'`. Narrowed manual runs (amd64-only / arm64-only) therefore publish the immutable tag only and never move `experimental-nightly`.
   - Add `provenance: false` to drop the ~81 kB attestation image from Docker Hub.
5. **Step 1b: native runners for nightly** (replaces QEMU, which took about 37 minutes for arm64)
   - `prepare` resolves tags, platforms and revisions once.
   - `build` runs once per platform on a native runner (`ubuntu-24.04`, `ubuntu-24.04-arm`; same Ubuntu release, set once as `UBUNTU` in the workflow) and pushes untagged by digest.
   - `merge` combines the digests into one image index with `docker buildx imagetools create` and pushes all tags at once. Tags only move when all platform builds succeeded.
   - The ref gate is unchanged: `develop` is multiarch, every other ref amd64 (one build job).
6. **Step 1c: version gate for nightly** (replaces the ref gate)
   - `prepare` reads the HumHub version of the core commit it builds from `protected/humhub/config/common.php` (e.g. `1.20` from `1.20.0-dev`).
   - Version `>= 1.20` (`MULTIARCH_SINCE`) is built for amd64 and arm64, older versions for amd64 only. Today: `experimental-nightly` multiarch, `stable-nightly` amd64.
   - If the version cannot be read, the run fails and no tag moves. There is no silent fallback to amd64, which would drop arm64 from a multiarch tag unnoticed.
   - No branch name is involved, so the same workflow is correct on `main` and `develop` and across the rotation.
7. **Step 2: separate release workflow for 1.20 and newer**
   - Prerequisite: Step 1b has proven itself for the nightly builds.
   - New file `docker-publish-release-multiarch.yml` with the same three jobs as Step 1b (`prepare`, `build` per platform on a native runner, `merge`), always amd64 and arm64. `docker-publish-release.yml` stays untouched for 1.19.x and older (amd64 only).
   - `merge` pushes all release tags in one step (version, immutable, `<minor>-beta`, and `<minor>` / `stable` where applicable), so no tag moves if one platform build fails.
   - Versions older than 1.20 are refused. Nothing calls the file yet, so merging it changes no build.
   - Test mode (manual run only): `test` pushes a single tag `<version>-test-nightly-<ts>-<sha>` and only prints the release tags a real run would push. The tag matches the immutable nightly pattern, so the nightly cleanup removes it. `core_ref` builds a core branch while the release tag does not exist yet:
     ```
     gh workflow run docker-publish-release-multiarch.yml --ref develop \
       -f release_tag=v1.20.0-beta.0 -f target_commitish=develop -f test=true -f core_ref=develop
     ```
8. **Step 3: routing** (must be on `main` before the first 1.20 beta)
   - `release-dispatcher.yml` sends 1.20 and newer to the new file, everything else (including tags without a readable version) to `docker-publish-release.yml`.
   - `docker-publish-release.yml` refuses 1.20 and newer.
   - Both are removed again when 1.19 is retired.
9. **Branch rotation (v1.20 release)**: current `develop` becomes new `main`; arm64 support rides forward automatically into new `main` and new `develop`. The v1.19 and v1.18 maintenance lines are unaffected (they stay on the amd64-only release workflow).
