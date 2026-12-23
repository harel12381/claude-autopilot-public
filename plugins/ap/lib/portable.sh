# shellcheck shell=bash
# Commands whose options are not the same with GNU's programs (Linux, Git Bash on Windows) and BSD's
# (macOS). Loaded with `source`; it defines functions.

# The form of `stat` this computer has, found once. Never one form and, when it fails, the other: a
# file that is gone fails too, and to GNU's stat `-f %m` means something else, a text and no time.
STAT_MTIME=(stat -c %Y)
case ${OSTYPE:-} in
  darwin* | *bsd*) # it can have GNU's stat first on PATH
    stat -c %Y / >/dev/null 2>&1 || STAT_MTIME=(stat -f %m) ;;
esac

file_mtime() { # path: when it last changed, in seconds since 1970; the time now when it is gone
  "${STAT_MTIME[@]}" "$1" 2>/dev/null || echo "$EPOCHSECONDS"
}
