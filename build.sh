#!/usr/bin/env bash
# Turns the action's inputs into one `kfg build` command and runs it.
# Every input arrives in an environment variable, never pasted into the script,
# so nothing a workflow passes can be read as shell.
set -euo pipefail

die() { printf '::error title=Kiri Forge::%s\n' "$*"; exit 1; }

# Prints each non-empty line of $1 with the spaces around it removed.
lines() {
  printf '%s\n' "$1" | while IFS= read -r line || [ -n "$line" ]; do
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    if [ -n "$line" ]; then printf '%s\n' "$line"; fi
  done
}

truthy() {
  case "$1" in
    true | True | TRUE | 1 | yes) return 0 ;;
    false | False | FALSE | 0 | no | "") return 1 ;;
    *) die "\"$1\" is not true or false." ;;
  esac
}

case "$(uname -s)" in
  MINGW* | MSYS* | CYGWIN*)
    [ -n "${KFG_WSL_DISTRO:-}" ] || die "Kiri Forge runs on Linux and macOS runners, or on Windows with wsl-distro set."
    here="${KFG_ACTION_PATH:-$(cd "$(dirname "$0")" && pwd)}"
    . "$here/wsl.sh"
    kfg_in_wsl build.sh
    exit 0 ;;
esac

# Inside WSL for a Windows runner: turns one Windows path into a WSL path. The path need
# not exist yet (an output file): only the drive's root is looked up with wslpath, and the
# rest is joined on with / in place of \. A relative path only has its \ turned into /.
# It runs inside $(...), so a failure is told on stderr and the caller stops the build.
win_to_wsl() {
  local p="$1" root rest
  case "$p" in
    [A-Za-z]:*)
      root="$(wslpath -u "${p%%:*}:\\" 2>/dev/null)" || root=""
      if [ -z "$root" ]; then
        printf 'Could not turn the Windows path "%s" into a WSL path: WSL does not see drive %s:.\n' "$p" "${p%%:*}" >&2
        return 1
      fi
      rest="${p#?:}"
      rest="${rest//\\//}"
      rest="${rest#/}"
      printf '%s\n' "${root%/}/$rest" ;;
    *) printf '%s\n' "${p//\\//}" ;;
  esac
}

# Inside WSL for a Windows runner: turn Windows paths in src= and dest= into WSL paths.
wsl_paths() {
  local line out f parts
  if [ "${KFG_IN_WSL:-}" != 1 ]; then printf '%s\n' "$1"; return; fi
  while IFS= read -r line; do
    out="" && IFS=, read -r -a parts <<<"$line"
    for f in ${parts[@]+"${parts[@]}"}; do
      case "$f" in
        src=?* | dest=?*) f="${f%%=*}=$(win_to_wsl "${f#*=}")" || exit 1 ;;
      esac
      out="${out:+$out,}$f"
    done
    printf '%s\n' "$out"
  done < <(lines "$1")
}
KFG_SECRETS="$(wsl_paths "${KFG_SECRETS:-}")" || die "A path in secrets could not be turned into a WSL path."
KFG_OUTPUT="$(wsl_paths "${KFG_OUTPUT:-}")" || die "The path in output could not be turned into a WSL path."
KFG_CACHE_FROM="$(wsl_paths "${KFG_CACHE_FROM:-}")" || die "A path in cache-from could not be turned into a WSL path."
KFG_CACHE_TO="$(wsl_paths "${KFG_CACHE_TO:-}")" || die "A path in cache-to could not be turned into a WSL path."

nl=$'\n'
args=(build --standalone)
# On a Mac, Kiri forwards the SSH agent to a RUN step for builds it runs itself,
# so a build that asks for the agent is sent to Kiri rather than run standalone.
# Kiri Forge still builds by itself when the same build pushes, writes a file,
# uses the cache inputs or names platforms; say so instead of promising the agent.
if [ "$(uname -s)" = Darwin ] && [ -n "$(lines "${KFG_SSH:-}")" ]; then
  args=(build)
  if truthy "${KFG_PUSH:-false}" || [ -n "${KFG_OUTPUT:-}" ] || [ -n "${KFG_PLATFORMS:-}" ] \
    || [ -n "${KFG_CACHE_REGISTRY:-}" ] || [ -n "$(lines "${KFG_CACHE_FROM:-}")" ] || [ -n "$(lines "${KFG_CACHE_TO:-}")" ]; then
    printf '::warning title=Kiri Forge::%s\n' "On a Mac the SSH agent reaches RUN steps only in a build that just loads the image. This build also pushes, writes a file, uses a cache or names platforms, so the agent may not be there."
  else
    echo "Sending the build to Kiri so the SSH agent can be forwarded."
  fi
fi

while IFS= read -r tag; do
  args+=(-t "$tag")
done < <(tags="${KFG_TAGS:-}" && lines "${tags//,/$nl}")

[ -n "${KFG_FILE:-}" ] && args+=(-f "$KFG_FILE")
[ -n "${KFG_PLATFORMS:-}" ] && args+=(--platform "$KFG_PLATFORMS")
[ -n "${KFG_TARGET:-}" ] && args+=(--target "$KFG_TARGET")

while IFS= read -r v; do args+=(--build-arg "$v"); done < <(lines "${KFG_BUILD_ARGS:-}")
while IFS= read -r v; do args+=(--label "$v"); done < <(lines "${KFG_LABELS:-}")
while IFS= read -r v; do args+=(--secret "$v"); done < <(lines "${KFG_SECRETS:-}")
while IFS= read -r v; do args+=(--ssh "$v"); done < <(lines "${KFG_SSH:-}")

if [ -n "${KFG_CACHE_REGISTRY:-}" ]; then
  args+=(--cache-from "type=registry,ref=$KFG_CACHE_REGISTRY,ignore-error=true")
  args+=(--cache-to "type=registry,ref=$KFG_CACHE_REGISTRY,mode=max")
fi
while IFS= read -r v; do args+=(--cache-from "$v"); done < <(lines "${KFG_CACHE_FROM:-}")
while IFS= read -r v; do args+=(--cache-to "$v"); done < <(lines "${KFG_CACHE_TO:-}")

[ -n "${KFG_OUTPUT:-}" ] && args+=(-o "$KFG_OUTPUT")
truthy "${KFG_PUSH:-false}" && args+=(--push)
truthy "${KFG_LOAD:-false}" && args+=(--load)
truthy "${KFG_NO_CACHE:-false}" && args+=(--no-cache)
truthy "${KFG_PULL:-false}" && args+=(--pull)

while IFS= read -r v; do args+=("$v"); done < <(lines "${KFG_ARGS:-}")

iid="$(mktemp)"
trap 'rm -f "$iid"' EXIT
args+=(--iidfile "$iid")
args+=("${KFG_CONTEXT:-.}")

printf '$ kfg'
printf ' %q' "${args[@]}"
printf '\n'

kfg "${args[@]}"

if [ -s "$iid" ] && [ -n "${GITHUB_OUTPUT:-}" ]; then
  printf 'imageid=%s\n' "$(head -n 1 "$iid")" >> "$GITHUB_OUTPUT"
fi
