#!/usr/bin/env bash
# Serialize the two large test compiles, preserving the configured compiler cache wrapper.
set -euo pipefail
# Cargo retries E2BIG with newline-delimited response files; inspect without rewriting argv.
classify_args=()
for arg in "$@"; do
  if [[ "$arg" == @* && -f "${arg#@}" ]]; then
    while IFS= read -r line || [ -n "$line" ]; do
      classify_args+=("$line")
    done < "${arg#@}"
  else
    classify_args+=("$arg")
  fi
done
crate_name= previous= test_unit=false
for arg in "${classify_args[@]}"; do
  if [ "$previous" = --crate-name ]; then crate_name=$arg; fi
  case "$arg" in
    --crate-name=*) crate_name=${arg#--crate-name=} ;;
    --test) test_unit=true ;;
  esac
  previous=$arg
done
command=("$@")
if [ -n "${HORIZON_TEST_RUSTC_WRAPPER:-}" ]; then
  command=("$HORIZON_TEST_RUSTC_WRAPPER" "$@")
fi
if $test_unit && { [ "$crate_name" = horizon_client ] || [ "$crate_name" = horizon_client_lib ]; }; then
  # Keep the lock in this shell, not in compiler/cache daemon descendants: the compiler runs with the
  # lock descriptor closed, so a background grandchild cannot inherit it and hold the lock after the
  # compiler exits (flock -o on util-linux; BusyBox flock has no -o, and vanilla-data.sh locks this way).
  # The descriptor is allocated (`{lock_fd}`) rather than a fixed fd 9, so nothing Cargo handed this
  # wrapper (a jobserver pipe, say) is overwritten.
  exec {lock_fd}>>"${RUNNER_TEMP:?}/horizon-lib-test-compile.lock"
  flock -x "$lock_fd"
  set +e
  "${command[@]}" {lock_fd}>&-
  status=$?
  set -e
  exec {lock_fd}>&-
  exit "$status"
fi
exec "${command[@]}"
