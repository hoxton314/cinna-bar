# Releasing

`.github/workflows/release.yml` runs when a `v*` tag is pushed. It makes a GitHub release with a
source tarball and the [`cinna-bar`](https://aur.archlinux.org/packages/cinna-bar) AUR package
that installs it. Nothing is published before a manual approval.

1. Set `version` in `bin/cinna-bar` and push that to `main`.
2. Tag it:
   ```sh
   git tag v0.2.0 && git push origin v0.2.0
   ```
3. The workflow runs the tests, creates a **draft** release and builds the package with `makepkg`.
4. Check the draft, then open the run in *Actions* and click **Review deployments → Approve**.
   This publishes the release, compares the public tarball with the checksum and pushes the
   `PKGBUILD` to the AUR.

If the build fails, fix it, delete the tag and the draft release, and tag again.

A version with a suffix, such as `0.2.0-beta.1`, becomes a GitHub pre-release and skips the AUR.

## One-time setup

- Environment `aur` (Settings → Environments) with the maintainer as **required reviewer** and a
  deployment rule allowing only `v*` tags. Without the reviewer nothing waits for approval.
- `AUR_USERNAME`, `AUR_EMAIL` and `AUR_SSH_PRIVATE_KEY` as secrets of that environment, so that
  only the approved job can read them.

## Testing the package locally

The scripts use the last commit, not the working tree.

```sh
.github/scripts/stage-release.sh 0.1.1 /tmp/release
.github/scripts/test-pkgbuild.sh /tmp/release 0.1.1
```
