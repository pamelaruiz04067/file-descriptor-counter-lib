#!/usr/bin/env bash
#
# Tests for file-descriptor-counter-lib.
#
# Run with: bash test_file_descriptor_counter_lib.sh
#
# The suite is deterministic: it never sleeps and never asserts on wall-clock
# time. The only environment dependency is /proc, which is required by the
# library itself.

set -euo pipefail

# Source the library under test. The path is resolved relative to this script
# so the suite can be run from any working directory.
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=file_descriptor_counter_lib.sh
source "${SCRIPT_DIR}/file_descriptor_counter_lib.sh"

# Simple TAP-like assertion helper. Prints ok/not ok and exits non-zero on the
# first failure, which keeps the output readable and the exit status correct.
assert_eq() {
  local expected="$1"
  local actual="$2"
  local label="$3"

  if [[ "$expected" == "$actual" ]]; then
    printf 'ok - %s\n' "$label"
  else
    printf 'not ok - %s\n' "$label"
    printf '  expected: %s\n' "$expected"
    printf '  actual:   %s\n' "$actual"
    exit 1
  fi
}

# Assert that a command fails (non-zero exit) and that its stderr contains a
# given substring. Used for the error-path tests.
assert_fails_with() {
  local needle="$1"
  shift
  local label="$1"
  shift

  local out status
  set +e
  out=$("$@" 2>&1)
  status=$?
  set -e

  if [[ "$status" -eq 0 ]]; then
    printf 'not ok - %s (expected failure, got success)\n' "$label"
    exit 1
  fi

  if [[ "$out" == *"$needle"* ]]; then
    printf 'ok - %s\n' "$label"
  else
    printf 'not ok - %s\n' "$label"
    printf '  expected stderr to contain: %s\n' "$needle"
    printf '  actual output: %s\n' "$out"
    exit 1
  fi
}

# --- Happy path: our own shell has at least the standard descriptors open. ---
# Bash keeps 0, 1, and 2 open, so the count for $$ must be >= 3. We do not
# assert an exact number because the test runner may have extra descriptors
# open; we only assert the lower bound the implementation guarantees.
count=$(fd_count "$$")
if [[ "$count" =~ ^[0-9]+$ ]] && [[ "$count" -ge 3 ]]; then
  printf 'ok - fd_count for current shell is a plausible integer (%s)\n' "$count"
else
  printf 'not ok - fd_count for current shell returned %s\n' "$count"
  exit 1
fi

# --- Liveness probe. ---
assert_eq "1" "$(fd_pid_alive "$$" && echo 1 || echo 0)" "fd_pid_alive reports the current shell alive"
assert_eq "0" "$(fd_pid_alive 999999999 && echo 1 || echo 0)" "fd_pid_alive reports a nonexistent PID dead"

# --- Missing PID. ---
assert_fails_with "missing PID" "fd_count with no argument fails" fd_count

# --- Invalid PID (non-numeric). ---
assert_fails_with "invalid PID" "fd_count rejects a non-numeric PID" fd_count "abc"
assert_fails_with "invalid PID" "fd_count rejects a path-traversal PID" fd_count "../1"
assert_fails_with "invalid PID" "fd_count rejects a negative PID" fd_count "-1"

# --- Nonexistent PID. ---
assert_fails_with "no such process" "fd_count fails for a nonexistent PID" fd_count 999999999

# --- fd_pid_alive argument validation. ---
assert_eq "0" "$(fd_pid_alive "" && echo 1 || echo 0)" "fd_pid_alive treats empty input as not alive"
assert_eq "0" "$(fd_pid_alive "abc" && echo 1 || echo 0)" "fd_pid_alive treats non-numeric input as not alive"

# --- Counting is stable across two immediate calls. ---
# We do not compare to a fixed number; we only require that the count is
# reproducible for a quiet process (our own shell) over a short window.
first=$(fd_count "$$")
second=$(fd_count "$$")
assert_eq "$first" "$second" "fd_count is stable across repeated calls"

printf '\nAll tests passed.\n'
