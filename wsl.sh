# Windows runners (Git Bash): run one of this action's scripts inside a WSL 2
# distro, as Linux. Sourced by install.sh and build.sh only when wsl-distro is set.

# The variables action.yml sets for its steps. Only these cross into WSL, so other
# KFG_* variables in the job stay on Windows.
KFG_WSL_VARS="KFG_VERSION KFG_INSTALL_DIR KFG_SANDBOX_SETUP KFG_WSL_DISTRO
KFG_TAGS KFG_PUSH KFG_LOAD KFG_PLATFORMS KFG_TARGET KFG_BUILD_ARGS KFG_LABELS
KFG_SECRETS KFG_SSH KFG_CACHE_REGISTRY KFG_CACHE_FROM KFG_CACHE_TO KFG_OUTPUT
KFG_NO_CACHE KFG_PULL KFG_ARGS"

# Sets KFG_SECRET_ENVS to the variable names that secrets read with env=NAME. A name is
# taken only from a comma-separated field that is exactly env=NAME. Names that would
# change how the scripts run inside WSL are refused.
kfg_secret_envs() {
  local line field name upper parts name_re='^[A-Za-z_][A-Za-z0-9_]*$'
  KFG_SECRET_ENVS=""
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [ -n "$line" ] || continue
    IFS=, read -r -a parts <<<"$line"
    for field in ${parts[@]+"${parts[@]}"}; do
      case "$field" in env=*) ;; *) continue ;; esac
      name="${field#env=}"
      [[ $name =~ $name_re ]] \
        || die "A secret's env= must name an environment variable (letters, digits and _), and \"$name\" does not."
      # Windows variable names ignore case, so compare in capitals.
      upper="$(printf '%s' "$name" | tr '[:lower:]' '[:upper:]')"
      case "$upper" in
        PATH | BASH_ENV | ENV | IFS | HOME | SHELL | WSLENV | PROMPT_COMMAND | LD_* | KFG_* | GITHUB_* | MSYS*)
          die "A secret cannot be read from the variable $name on Windows: it would change how the build runs inside WSL. Put the secret in another variable." ;;
      esac
      KFG_SECRET_ENVS="${KFG_SECRET_ENVS:+$KFG_SECRET_ENVS }$name"
    done
  done <<<"${KFG_SECRETS:-}"
}

# Turns a path that may be relative with \ into one with /. Absolute Windows paths are
# left for WSLENV's /p to convert.
kfg_slashes() { printf '%s' "${1//\\//}"; }

kfg_in_wsl() {
  local script="$1" pass=KFG_IN_WSL/u v
  command -v wsl.exe >/dev/null 2>&1 || die "wsl-distro is set, but this Windows runner has no WSL."
  # Git Bash rewrites anything that looks like a Unix path on its way to wsl.exe.
  export MSYS_NO_PATHCONV=1 MSYS2_ENV_CONV_EXCL='*'
  wsl.exe -d "$KFG_WSL_DISTRO" --exec true >/dev/null 2>&1 \
    || die "The WSL distro \"$KFG_WSL_DISTRO\" does not start. wsl.exe -l -v lists the distros."
  # WSL sees only the variables named in WSLENV. /u passes a variable from Windows to WSL
  # only; /p turns a Windows path into a WSL one.
  for v in KFG_ACTION_PATH GITHUB_OUTPUT; do
    if [ -n "${!v:-}" ]; then export "$v=$(cygpath -w "${!v}")"; pass="$pass:$v/up"; fi
  done
  for v in KFG_CONTEXT KFG_FILE; do
    [ -n "${!v:-}" ] || continue
    case "${!v}" in
      [A-Za-z]:* | /*) export "$v=$(cygpath -w "${!v}")"; pass="$pass:$v/up" ;;
      *) export "$v=$(kfg_slashes "${!v}")"; pass="$pass:$v/u" ;;
    esac
  done
  for v in $KFG_WSL_VARS; do pass="$pass:$v/u"; done
  # Secrets read from the environment need their variables passed too.
  kfg_secret_envs
  for v in $KFG_SECRET_ENVS; do pass="$pass:$v/u"; done
  export KFG_IN_WSL=1 WSLENV="${WSLENV:+$WSLENV:}$pass"
  # shellcheck disable=SC2016 # expanded inside WSL, not here
  wsl.exe -d "$KFG_WSL_DISTRO" --exec bash -c \
    'PATH="${KFG_INSTALL_DIR:-$HOME/.local/bin}:/usr/local/bin:$PATH"; exec bash "$KFG_ACTION_PATH/$0"' "$script"
}
