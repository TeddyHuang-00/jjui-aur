#!/usr/bin/env bash
# Renders the AUR repository for jjui-bin, if upstream has moved on.
#
#   scripts/render.sh OUTDIR
#
# It reads the latest GitHub release of idursun/jjui, compares it with what
# the AUR package has now, and, when they differ, writes PKGBUILD and
# .gitignore into OUTDIR (plus the version-independent jjui-bin.install).
# The .SRCINFO is left to whoever publishes OUTDIR (makepkg --printsrcinfo).
#
# The pkgrel follows these rules:
#   - a new upstream version starts again at 1;
#   - the same version with a re-uploaded asset (checksum changed) bumps
#     pkgrel by one;
#   - FORCE=true bumps pkgrel by one even when upstream is unchanged, to
#     publish a change to the template.
#
# Upstream tags releases "vX.Y.Z" while the package's pkgver is "X.Y.Z"; the
# release assets are named with the bare version, the download URL with the v.
#
# Needs gh (authenticated, e.g. GH_TOKEN in Actions), jq, curl, git.
# When run in GitHub Actions it writes changed=true|false and
# version=PKGVER-PKGREL to $GITHUB_OUTPUT.
set -euo pipefail

out=${1:?outdir}
pkgname=jjui-bin
upstream_repo=idursun/jjui
force=${FORCE:-false}
here=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

output() { [[ -n "${GITHUB_OUTPUT:-}" ]] && echo "$1=$2" >>"$GITHUB_OUTPUT"; return 0; }

gh api "repos/$upstream_repo/releases/latest" >"$work/release.json"
tag=$(jq -r .tag_name "$work/release.json")
[[ "$tag" =~ ^v[0-9]+(\.[0-9]+)*$ ]] || {
	echo "::error::unexpected upstream tag '$tag'" >&2
	exit 1
}
upver=${tag#v}

# asset ARCH prints "NAME SHA256" of the release's linux .zip for that arch.
asset() {
	jq -r --arg a "$1" --arg v "$upver" '
		[.assets[] | select(.name == ("jjui-\($v)-linux-\($a).zip"))]
		| if length == 1 then .[0] | "\(.name) \(.digest // "")" else empty end
	' "$work/release.json"
}

declare -A file sha
for pair in x86_64:amd64 aarch64:arm64; do
	arch=${pair%%:*} ziparch=${pair##*:}
	read -r name digest < <(asset "$ziparch") || {
		echo "::error::release $tag has no single linux-$ziparch .zip" >&2
		exit 1
	}
	file[$arch]=$name
	if [[ "$digest" == sha256:* ]]; then
		sha[$arch]=${digest#sha256:}
	else
		# No digest from the API: download and hash it ourselves.
		curl -fsSL --retry 3 -o "$work/$name" \
			"https://github.com/$upstream_repo/releases/download/$tag/$name"
		sha[$arch]=$(sha256sum "$work/$name" | cut -d' ' -f1)
	fi
done

# The license is fetched from the tag, not the release assets, so hash it.
lic_url="https://raw.githubusercontent.com/$upstream_repo/refs/tags/$tag/LICENSE"
curl -fsSL --retry 3 -o "$work/LICENSE" "$lic_url"
sha[license]=$(sha256sum "$work/LICENSE" | cut -d' ' -f1)

# What the AUR has now.
cur_ver="" cur_rel=0 cur_sha=""
if git clone -q --depth 1 "https://aur.archlinux.org/$pkgname.git" "$work/aur" 2>/dev/null &&
	[[ -f "$work/aur/.SRCINFO" ]]; then
	srcinfo="$work/aur/.SRCINFO"
	cur_ver=$(sed -n 's/^\tpkgver = //p' "$srcinfo")
	cur_rel=$(sed -n 's/^\tpkgrel = //p' "$srcinfo")
	cur_sha=$(sed -n 's/^\tsha256sums_x86_64 = //p' "$srcinfo" | head -n1)
fi
echo "$pkgname: AUR has ${cur_ver:-nothing}-$cur_rel; upstream has $upver"

if [[ "$upver" != "$cur_ver" ]]; then
	pkgrel=1
elif [[ "${sha[x86_64]}" != "$cur_sha" || "$force" == true ]]; then
	pkgrel=$((${cur_rel%%.*} + 1))
else
	echo "$pkgname is up to date"
	output changed false
	exit 0
fi

mkdir -p "$out"
sed -e "s|@PKGVER@|$upver|" \
	-e "s|@PKGREL@|$pkgrel|" \
	-e "s|@SHA_LICENSE@|${sha[license]}|" \
	-e "s|@SHA_X86_64@|${sha[x86_64]}|" \
	-e "s|@SHA_AARCH64@|${sha[aarch64]}|" \
	"$here/PKGBUILD.in" >"$out/PKGBUILD"
cp "$here/aur.gitignore" "$out/.gitignore"
cp "$here/jjui-bin.install" "$out/jjui-bin.install"

echo "$pkgname: rendered $upver-$pkgrel into $out"
output changed true
output version "$upver-$pkgrel"
