# Windows runners (Git Bash): run one of this action's scripts inside a WSL 2
# distro, as Linux. Sourced by install.sh and build.sh only when wsl-distro is set.
kfg_in_wsl() {
  local script="$1" pass=KFG_IN_WSL v
  command -v wsl.exe >/dev/null 2>&1 || die "wsl-distro is set, but this Windows runner has no WSL."
  # Git Bash rewrites anything that looks like a Unix path on its way to wsl.exe.
  export MSYS_NO_PATHCONV=1 MSYS2_ENV_CONV_EXCL='*'
  wsl.exe -d "$KFG_WSL_DISTRO" --exec true >/dev/null 2>&1 \
    || die "The WSL distro \"$KFG_WSL_DISTRO\" does not start. wsl.exe -l -v lists the distros."
  # WSL sees only the variables named in WSLENV; /p turns a Windows path into a WSL one.
  for v in $(compgen -e); do
    case "$v" in
      KFG_ACTION_PATH | GITHUB_OUTPUT) export "$v=$(cygpath -w "${!v}")"; pass="$pass:$v/p" ;;
      KFG_CONTEXT | KFG_FILE)
        case "${!v}" in
          [A-Za-z]:* | /*) export "$v=$(cygpath -w "${!v}")"; pass="$pass:$v/p" ;;
          *) pass="$pass:$v" ;;
        esac ;;
      KFG_*) pass="$pass:$v" ;;
    esac
  done
  # Secrets read from the environment need their variables passed too.
  for v in $(printf '%s\n' "${KFG_SECRETS:-}" | sed -n 's/.*env=\([A-Za-z_][A-Za-z0-9_]*\).*/\1/p'); do
    pass="$pass:$v"
  done
  export KFG_IN_WSL=1 WSLENV="${WSLENV:+$WSLENV:}$pass"
  # shellcheck disable=SC2016 # expanded inside WSL, not here
  wsl.exe -d "$KFG_WSL_DISTRO" --exec bash -c \
    'PATH="${KFG_INSTALL_DIR:-$HOME/.local/bin}:/usr/local/bin:$PATH"; exec bash "$KFG_ACTION_PATH/$0"' "$script"
}
