#!/usr/bin/env bash
# Installs Kiri Forge on a GitHub Actions runner: downloads the release, checks its
# signature and checksum, puts kiri-forge and kfg on the PATH, and on Ubuntu gives the
# build sandbox the AppArmor profile it needs.
set -euo pipefail

# The key that signs every Kiri Forge release's SHA256SUMS.
KEY_FINGERPRINT="900CB63F75328B627AF5549353263AE758141A6B"
REPO_URL="https://github.com/libracoder/kiri-forge"

say() { printf '%s\n' "$*"; }
die() { printf '::error title=Kiri Forge::%s\n' "$*"; exit 1; }
warn() { printf '::warning title=Kiri Forge::%s\n' "$*"; }

here="${KFG_ACTION_PATH:-$(cd "$(dirname "$0")" && pwd)}"
version="${KFG_VERSION:-latest}"
version="${version#v}"

case "$(uname -s)" in
  Linux) os=linux ;;
  Darwin) os=darwin ;;
  MINGW* | MSYS* | CYGWIN*)
    [ -n "${KFG_WSL_DISTRO:-}" ] \
      || die "Kiri Forge runs on Linux and macOS runners. On Windows, set wsl-distro to build in a WSL 2 distro. This runner is $(uname -s)."
    . "$here/wsl.sh"
    kfg_in_wsl install.sh
    say "kfg is installed in the WSL distro $KFG_WSL_DISTRO, not on Windows: run it with wsl.exe -d $KFG_WSL_DISTRO -- bash -lc 'kfg ...'."
    exit 0 ;;
  *) die "Kiri Forge runs on Linux and macOS runners. This runner is $(uname -s)." ;;
esac
case "$(uname -m)" in
  x86_64 | amd64) arch=x86_64 ;;
  aarch64 | arm64) if [ "$os" = darwin ]; then arch=arm64; else arch=aarch64; fi ;;
  *) die "No Kiri Forge build for this processor: $(uname -m)." ;;
esac

fetch() { curl -fsSL --retry 3 --retry-delay 2 --proto '=https' --tlsv1.2 -o "$2" "$1"; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

if [ "$version" = latest ]; then
  fetch "$REPO_URL/releases/latest/download/latest-forge-$os-$arch.json" "$work/latest.json" \
    || die "Could not find the latest Kiri Forge release."
  version="$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$work/latest.json" | head -n 1)"
fi
if ! printf '%s' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.]+)?$'; then
  die "\"$version\" is not a Kiri Forge version. Use a number such as 0.1.0, or latest."
fi

file="kiri-forge-$version-$os-$arch.tar.gz"
base="$REPO_URL/releases/download/v$version"
say "Kiri Forge $version for $os/$arch"
fetch "$base/$file" "$work/$file" || die "Kiri Forge $version has no download for $os/$arch."
fetch "$base/SHA256SUMS" "$work/SHA256SUMS" || die "Kiri Forge $version has no SHA256SUMS."
fetch "$base/SHA256SUMS.asc" "$work/SHA256SUMS.asc" || die "Kiri Forge $version has no signature for SHA256SUMS."

# 1. SHA256SUMS must be signed by the Kiri release key that ships with this action.
if command -v gpgv >/dev/null 2>&1; then
  status="$(gpgv --keyring "$here/keys/kiri-releases.gpg" --status-fd 1 "$work/SHA256SUMS.asc" "$work/SHA256SUMS" 2>/dev/null || true)"
elif command -v gpg >/dev/null 2>&1; then
  status="$(gpg --batch --no-default-keyring --keyring "$here/keys/kiri-releases.gpg" --status-fd 1 --verify "$work/SHA256SUMS.asc" "$work/SHA256SUMS" 2>/dev/null || true)"
else
  die "gpgv is needed to check the download's signature and is not on this runner."
fi
printf '%s\n' "$status" | grep -q "^\[GNUPG:\] VALIDSIG $KEY_FINGERPRINT " \
  || die "The checksum file for Kiri Forge $version is not signed by the Kiri release key. Nothing was installed."

# 2. The download must match the signed checksum.
want="$(awk -v f="$file" '$2 == f || $2 == "*" f { print $1 }' "$work/SHA256SUMS" | head -n 1)"
[ -n "$want" ] || die "SHA256SUMS does not list $file."
if command -v sha256sum >/dev/null 2>&1; then
  got="$(sha256sum "$work/$file" | awk '{ print $1 }')"
else
  got="$(shasum -a 256 "$work/$file" | awk '{ print $1 }')"
fi
[ "$got" = "$want" ] || die "The download does not match its signed checksum. Nothing was installed."
say "Signature and checksum are good."

tar -xzf "$work/$file" -C "$work" kiri-forge

# 3. Put it on the PATH.
as_root=""
dest="${KFG_INSTALL_DIR:-}"
if [ -z "$dest" ]; then
  if [ "$(id -u)" = 0 ]; then
    dest=/usr/local/bin
  elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
    dest=/usr/local/bin
    as_root=sudo
  else
    dest="$HOME/.local/bin"
  fi
else
  mkdir -p "$dest" 2>/dev/null || true
  if [ ! -w "$dest" ] && [ "$(id -u)" != 0 ] && command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
    as_root=sudo
  fi
fi
$as_root mkdir -p "$dest"
$as_root install -m 0755 "$work/kiri-forge" "$dest/kiri-forge"
$as_root ln -sf kiri-forge "$dest/kfg"
if [ -n "${GITHUB_PATH:-}" ]; then printf '%s\n' "$dest" >> "$GITHUB_PATH"; fi
export PATH="$dest:$PATH"

# 4. Ubuntu 24.04 and later stop ordinary users creating the namespaces the build
#    sandbox needs. Give Kiri Forge, and only Kiri Forge, a profile that allows it.
knob=/proc/sys/kernel/apparmor_restrict_unprivileged_userns
if [ "$os" = linux ] && [ "${KFG_SANDBOX_SETUP:-true}" = true ] && [ "$(id -u)" != 0 ] \
  && [ -r "$knob" ] && [ "$(cat "$knob")" = 1 ]; then
  if command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null && command -v apparmor_parser >/dev/null 2>&1; then
    sudo tee /etc/apparmor.d/kiri-forge >/dev/null <<EOF
abi <abi/4.0>,
include <tunables/global>

profile kiri-forge $dest/{kiri-forge,kfg} flags=(unconfined) {
  userns,
  include if exists <local/kiri-forge>
}
EOF
    if sudo apparmor_parser -r /etc/apparmor.d/kiri-forge; then
      say "AppArmor profile for Kiri Forge is loaded."
    else
      warn "Could not load the AppArmor profile for Kiri Forge. RUN steps may be refused; see the Ubuntu note in the Kiri Forge README."
    fi
  else
    warn "This runner restricts user namespaces and has no sudo, so RUN steps may be refused. Run the job as root, or see the Ubuntu note in the Kiri Forge README."
  fi
fi

installed="$("$dest/kfg" version)"
say "$installed"
if [ -n "${GITHUB_OUTPUT:-}" ]; then printf 'version=%s\n' "$version" >> "$GITHUB_OUTPUT"; fi
