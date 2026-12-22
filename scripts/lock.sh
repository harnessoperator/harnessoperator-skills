#!/usr/bin/env bash
# harnessoperator-skills — the lock that decision-log.sh and plan-run.sh share. It is
# sourced by them, never run by itself.
#
# Usage: . lock.sh; take_lock <file> <tries>    returns 0 once this process holds <file>
#        rm -f <file>                           gives it back
#
# Why a file made by bash and not a folder made by mkdir: the mkdir of Ubuntu 26.04
# (uutils coreutils, seen in 0.8.0 and 0.10.0) exits 0 for a caller that lost the race, so
# two sessions both held the lock (uutils/coreutils#13970). With noclobber (set -C) bash
# itself opens the file with O_EXCL: the kernel lets one caller in, and no other tool is
# asked. It works the same in bash 3.2. Tests: bash tests/test-checkpoint.sh

# Makes <file> holding this process's id; fails when it exists, as a folder too, which is
# how older versions of these scripts locked.
make_lock() { (set -C; echo $$ > "$1") 2>/dev/null; }

# True for a lock whose holder can no longer give it back: its process is gone, or it has
# named no process for over a minute (killed before it could write, or an old folder lock).
# shortcut: callers must see each other's processes. Two containers that share one folder do
# not, so each finds the other's lock stale; add the host's name to the lock if that is used.
lock_is_stale() {
  local holder=; { read -r holder < "$1"; } 2>/dev/null
  if [ -n "$holder" ]; then ! kill -0 "$holder" 2>/dev/null
  else [ -n "$(find "$1" -maxdepth 0 -mmin +1 2>/dev/null)" ]; fi
}

# Many callers can find the same stale lock at once, and a slow one must not remove the
# fresh lock that a quick one has taken since. So only the holder of a second lock may
# remove it, and it looks again first: nobody else can change a stale lock meanwhile.
# shortcut: a caller killed inside this function leaves the second lock, which goes after a
# minute without that protection; upgrade to flock(1) if two callers ever share a lock.
break_lock() {
  if make_lock "$1.break"; then
    lock_is_stale "$1" && rm -rf "$1"
    rm -f "$1.break"
  elif [ -n "$(find "$1.break" -maxdepth 0 -mmin +1 2>/dev/null)" ]; then rm -f "$1.break"; fi
}

take_lock() {
  local left=$2
  until make_lock "$1"; do
    if lock_is_stale "$1"; then break_lock "$1"; fi
    left=$((left - 1)); [ "$left" -gt 0 ] || return 1
    sleep 0.05
  done
}
