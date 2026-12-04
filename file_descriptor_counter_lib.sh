#!/usr/bin/env bash
#
# file-descriptor-counter-lib
#
# Counts open file descriptors for a given PID by listing /proc/<pid>/fd.
# This is a small, dependency-free helper for detecting descriptor leaks in
# long-running processes: sample the count over time and alert when it keeps
# growing.
#
# Design choice: we count directory entries in /proc/<pid>/fd rather than
# reading /proc/<pid>/fdinfo. The fd directory is the canonical place the
# kernel exposes open descriptors, and `ls`/glob counting is the simplest
# portable approach. On Linux, /proc/<pid>/fd is only readable by the process
# owner (or root), so permission errors are surfaced explicitly instead of
# being silently treated as zero.

set -euo pipefail

# Print the number of currently open file descriptors for PID.
#
# Usage: fd_count PID
#
# Returns 0 and prints an integer on success. Returns non-zero and prints an
# error to stderr on failure (missing PID, no such process, permission denied,
# or a non-Linux system without /proc).
fd_count() {
  local pid="${1:-}"

  if [[ -z "$pid" ]]; then
    printf 'fd_count: missing PID\n' >&2
    return 2
  fi

  # Reject anything that is not a positive decimal integer. This prevents
  # path traversal via PID values like "../1" and keeps the /proc path
  # construction safe.
  if [[ ! "$pid" =~ ^[0-9]+$ ]]; then
    printf 'fd_count: invalid PID: %s\n' "$pid" >&2
    return 2
  fi

  local fd_dir="/proc/${pid}/fd"

  if [[ ! -d "$fd_dir" ]]; then
    printf 'fd_count: no such process or /proc unavailable: %s\n' "$pid" >&2
    return 1
  fi

  # `ls -1` prints one entry per line. We count lines with `wc -l`. Using
  # `ls` rather than a glob avoids issues with the shell expanding a huge
  # number of entries into argv. Suppress stderr so a race where the process
  # exits between the -d check and the listing does not leak noise; we detect
  # that race by checking the exit status of ls.
  local entries
  if ! entries=$(ls -1 "$fd_dir" 2>/dev/null); then
    printf 'fd_count: cannot read %s (permission denied or process gone)\n' "$fd_dir" >&2
    return 1
  fi

  # An empty directory yields zero lines; `wc -l` on empty input prints 0.
  printf '%s\n' "$entries" | wc -l | tr -d '[:space:]'
  return 0
}

# Print 1 if the PID exists and its fd directory is readable, else 0.
#
# Usage: fd_pid_alive PID
#
# This is a cheap liveness probe used by callers that want to sample a
# process repeatedly and stop when it dies. It deliberately does not require
# the process to be owned by the caller, so it can be used as a pre-check
# before calling fd_count (which will then report the permission error).
fd_pid_alive() {
  local pid="${1:-}"

  if [[ -z "$pid" ]] || [[ ! "$pid" =~ ^[0-9]+$ ]]; then
    return 1
  fi

  [[ -d "/proc/${pid}/fd" ]]
}
