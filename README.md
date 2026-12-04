# file-descriptor-counter-lib

Counts the open file descriptors of a process by listing `/proc/<pid>/fd`.

```bash
source file_descriptor_counter_lib.sh

count=$(fd_count $$)
echo "this shell has $count open file descriptors"

if fd_pid_alive 1234; then
  echo "pid 1234 is alive with $(fd_count 1234) descriptors"
fi
```

## Why this exists

Long-running services leak file descriptors: a socket that is never closed, a
log file reopened on every rotation, a pipe whose read end is forgotten. The
symptom is a slow climb in `ls /proc/<pid>/fd | wc -l` until the process hits
`EMFILE` and starts failing unrelated operations. This library packages that
one-liner so a monitor can sample it on a schedule without shelling out to
`lsof` (which is not installed everywhere and is heavier than a directory
listing).

The trade-off is deliberate: we read the `/proc/<pid>/fd` directory instead of
`/proc/<pid>/fdinfo`. The `fd` directory is the canonical list of open
descriptors and is cheap to enumerate; `fdinfo` carries extra per-descriptor
detail that a leak detector does not need. The cost is that the count is only
available on Linux and only to a caller who can read the target's `/proc` entry
(the process owner, or root). On any other platform, or without permission,
the function fails loudly rather than returning a misleading zero.

## API

### `fd_count PID`

Prints the number of open file descriptors for `PID` and returns 0. Returns
non-zero and writes a message to stderr if `PID` is missing, not a positive
decimal integer, does not exist, or its `/proc` entry cannot be read.

### `fd_pid_alive PID`

Returns 0 if `/proc/<PID>/fd` exists and is a directory, 1 otherwise. This is a
cheap liveness probe; it does not distinguish "alive but not readable" from
"gone", so pair it with `fd_count` when you need the actual number.

## The awkward edge

The count is a snapshot, so a process that opens and closes descriptors in a
tight loop will give noisy readings. Sample over a window and look at the
trend, not a single value. Also, `/proc/<pid>/fd` is only readable by the
owner (or root): from a different user, `fd_count` reports a permission error
rather than a zero, which is the correct signal but easy to misread as a
missing process. Check `fd_pid_alive` first if you need to tell the two apart.
