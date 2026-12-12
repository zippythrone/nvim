#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

# Use this checkout and the installed plugins, keeping test logs, swap, undo
# and caches out of the user's editing session.
scratch=$(mktemp -d "${TMPDIR:-/tmp}/nvim-tests.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
export XDG_CONFIG_HOME="$scratch/config" XDG_STATE_HOME="$scratch/state"
export XDG_CACHE_HOME="$scratch/cache" NVIM_LOG_FILE="$scratch/nvim.log"
mkdir "$XDG_CONFIG_HOME"
ln -s "$PWD" "$XDG_CONFIG_HOME/${NVIM_APPNAME:-nvim}"

run_config_test() {
  # A startup error or an assertion before the test's own exit handler
  # would otherwise leave a headless editor waiting for input.
  nvim --headless -i NONE \
    '+if v:errmsg != "" | cquit 1 | endif' \
    "+luafile $1" \
    '+if v:errmsg != "" | cquit 1 | endif'
}

for test in tests/*.lua; do
  printf '\n%s\n' "$test"
  case "$test" in
    tests/terminal_navigation.lua)
      TMUX="$scratch/tmux,0,0" run_config_test "$test" ;;
    tests/editing_workflows.lua)
      run_config_test "$test" ;;
    *)
      nvim --headless -u NONE -i NONE -l "$test" ;;
  esac
done
printf '\nAll Neovim tests passed.\n'
