# jjui-aur

Keeps the AUR package [jjui-bin](https://aur.archlinux.org/packages/jjui-bin)
in step with the latest GitHub release of
[idursun/jjui](https://github.com/idursun/jjui).

The package repackages upstream's own prebuilt `jjui` binary for x86_64
(`amd64`) and aarch64 (`arm64`), straight from the release `.zip`.

## How it works

`.github/workflows/update.yml` runs once a day. `scripts/render.sh` reads
the latest upstream release (asset names and SHA-256 digests from the GitHub
API), hashes the tag's `LICENSE`, compares it with the package's current
`.SRCINFO` on the AUR, and when upstream has moved on renders `PKGBUILD.in`
into a package directory (alongside `jjui-bin.install` and `.gitignore`),
which [github-actions-deploy-aur](https://github.com/KSXGitHub/github-actions-deploy-aur)
test-builds and pushes.

Upstream tags releases `vX.Y.Z`; the package's `pkgver` is the bare `X.Y.Z`,
and the asset names use the bare version while the download URL uses the `v`.

pkgrel: a new upstream version resets it to 1; a re-uploaded asset of the same
version, or a forced run, bumps it by one.

## Manual runs

```sh
gh workflow run update.yml                  # check now
gh workflow run update.yml -f force=true    # republish after editing PKGBUILD.in
```

Locally: `scripts/render.sh /tmp/out`.

Needs the `AUR_PRIVATE_KEY` secret: an SSH key registered on the AUR account
that maintains the package.
