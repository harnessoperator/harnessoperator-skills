#!/usr/bin/env bash
# harnessoperator-skills — hands out the steps of an approved plan to any number of agents.
#
# Usage: plan-run.sh waves   <PLAN.md>                      batches that can run together; "widest: N"
#        plan-run.sh cost    <PLAN.md>                      steps per model and by size, with totals
#        plan-run.sh ready   <PLAN.md> [models]             steps that can start now (models: sonnet,opus)
#        plan-run.sh next    <PLAN.md> <agent> [models] [--max N]
#                                                           claim the first ready step; prints its id, or
#                                                           GATE <id> <approver>, WAIT, FULL r/N, BLOCKED ..., ALL DONE
#        plan-run.sh claim   <PLAN.md> <id> <agent>         claim one named step, only if it is ready
#        plan-run.sh done    <PLAN.md> <id> <evidence>      record a finished step
#        plan-run.sh fail    <PLAN.md> <id> <reason>        record a claimed step that stopped
#        plan-run.sh refuted <PLAN.md> <id> <evidence>      a spike said no-go: its dependants stay blocked
#        plan-run.sh release <PLAN.md> <id> [--force]       give a step back for another attempt (two at most)
#        plan-run.sh approve <PLAN.md> <id> <user's words>  open a one-way door with the user's yes
#        plan-run.sh status  <PLAN.md>                      every step, where it stands, and what comes next
#        plan-run.sh order   <PLAN.md> <id>                 the complete work order for one step
#        plan-run.sh rebase  <PLAN.md>                      after the plan changed: re-open only changed steps
#
# Why this exists: a plan that works for one agent must work unchanged for two or twenty.
# Dependencies fix the order, written paths (files, or shared things such as `port:8765`) fix
# what may not run together, a one-way door waits for a person, and nothing else is assumed,
# so a swarm of any size takes whatever is ready and never two things that collide.
#
# State is one folder next to the plan (PLAN.run/): a claim is `mkdir`, which is atomic on
# every filesystem, so two agents can never hold the same step; .done, .fail, .refuted and
# .approved markers record outcomes; log.tsv is the append-only ledger (time, step, event,
# agent, model, attempt, evidence). The folder is stamped with a checksum of the plan's
# Steps section, so markers from an older plan can never count for a changed one.
# Reads (waves, cost, ready, status, order) never create the folder.
# Needs bash 3.2+, a POSIX awk, cksum and the sibling plan-check.sh. Tests: bash tests/test-checkpoint.sh

here=$(cd "$(dirname "$0")" && pwd)
cmd=$1 plan=$2
usage="usage: plan-run.sh waves|cost|ready|next|claim|done|fail|refuted|release|approve|status|order|rebase <PLAN.md> ..."
[ -f "$plan" ] || { echo "$usage" >&2; exit 2; }
run="${plan%.md}.run"
plandir=$(cd "$(dirname "$plan")" && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/plan-run.XXXXXX") || exit 2
locked=
cleanup() { [ -n "$locked" ] && rm -rf "$run/.lock"; rm -rf "$tmp"; }
trap cleanup EXIT
# A reader that quits early (`| head`) is not an error worth printing.
trap 'exit 0' PIPE

die() { echo "plan-run: $*" >&2; exit 1; }
now() { date +%FT%T; }

# The plan is parsed once per call; every question below reads this table.
bash "$here/plan-check.sh" steps "$plan" > "$tmp/steps" || exit 2

valid_id() { case $1 in ''|*[!0-9.]*|.*|*.|*..*) return 1;; esac; return 0; }
col() { awk -F'\t' -v id="$1" -v c="$2" '$1 == id { print $c; exit }' "$tmp/steps"; }
need_leaf() {
  valid_id "$1" || die "\"$1\" is not a step id"
  [ "$(col "$1" 2)" = 0 ] || die "step $1 is not a step of this plan that can be worked on (no such id, or a parent, which finishes when its steps do)"
}
# A header line "- key: value", above the first "## ".
header() { awk -v k="$1" '{ sub(/\r$/, "") } /^## / { exit } index($0, "- " k ": ") == 1 { print substr($0, length(k) + 5); exit }' "$plan"; }
# A path from the header: "~" is home, a relative path is relative to the plan.
resolve() { p=$1; case $p in "~"/*) p="$HOME/${p#\~/}";; /*) ;; ''|none) p=;; *) p="$plandir/$p";; esac; printf '%s' "$p"; }
need_approved() { st=$(header status); [ "$st" = approved ] || die "the plan is not approved (status: ${st:-none}); /plan sets it on the user's yes"; }

# --- plan version ---------------------------------------------------------------------------
sum() { cksum | awk '{ print $1 "-" $2 }'; }
steps_sha() { awk '{ sub(/\r$/, "") } /^## / { p = ($0 ~ /^## Steps/) } p' "$plan" | sum; }
# One checksum per step block (heading to the next heading), so a rebase can tell which changed.
step_hashes() {
  mkdir -p "$tmp/s"
  awk -v d="$tmp/s" '
    { sub(/\r$/, "") }
    /^## / { on = ($0 ~ /^## Steps/); if (f != "") close(f); f = ""; next }
    on && /^###+ / { h = $0; sub(/^#+ +/, "", h); n = h; sub(/[ \t].*$/, "", n); sub(/\.$/, "", n); if (f != "") close(f); f = d "/" n }
    on && f != "" { print > f }' "$plan"
  for f in "$tmp/s"/*; do [ -f "$f" ] && printf '%s\t%s\n' "$(basename "$f")" "$(sum < "$f")"; done
}
stamp() { [ -f "$run/plan.sha" ] && return; steps_sha > "$run/plan.sha"; step_hashes > "$run/hashes"; }
changed() { [ -f "$run/plan.sha" ] && [ "$(cat "$run/plan.sha")" != "$(steps_sha)" ]; }
need_fresh() { changed && { echo "plan-run: the plan's steps changed since this run started: run \`plan-run.sh rebase $plan\`, which keeps only the steps whose text is unchanged" >&2; exit 5; }; return 0; }

# --- lock -----------------------------------------------------------------------------------
# Several agents call this at once, so every decision (is it ready, does it collide, claim
# it) happens under one lock. The holder writes its pid into the lock; a waiter that finds
# the holder dead removes the lock at once instead of waiting it out.
lock() {
  mkdir -p "$run"; i=0; nopid=0
  while ! mkdir "$run/.lock" 2>/dev/null; do
    i=$((i + 1)); pid=$(cat "$run/.lock/pid" 2>/dev/null)
    if [ -z "$pid" ]; then nopid=$((nopid + 1)); else nopid=0; fi
    # Dead holder, or a lock that has shown no pid for 2 s (its holder died right after mkdir).
    if { [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; } || [ $nopid -gt 40 ]; then
      # Rename first: of two waiters that both saw it dead, only one rename succeeds.
      # shortcut: a waiter can still rename a lock taken in the instant between its read and its
      # rename; it puts that one back when the pid inside is not the dead one. Rare; upgrade to
      # flock(1) if it ever shows up in log.tsv as two claims of one step.
      if mv "$run/.lock" "$run/.lock.stale.$$" 2>/dev/null; then
        if [ "$(cat "$run/.lock.stale.$$/pid" 2>/dev/null)" = "$pid" ] && [ -n "$pid" ] || [ $nopid -gt 40 ]; then rm -rf "$run/.lock.stale.$$"
        else mv "$run/.lock.stale.$$" "$run/.lock" 2>/dev/null || rm -rf "$run/.lock.stale.$$"; fi
      fi
      nopid=0; continue
    fi
    [ $i -gt 1200 ] && { echo "plan-run: could not take the lock in 60 s" >&2; exit 3; }
    sleep 0.05
  done
  locked=1; echo $$ > "$run/.lock/pid"
}

# --- ledger ---------------------------------------------------------------------------------
attempts() { [ -f "$run/log.tsv" ] && awk -F'\t' -v id="$1" '$2 == id && $3 == "claim" { n++ } END { print n + 0 }' "$run/log.tsv" || echo 0; }
claimer() { head -1 "$run/$1.claim/by" 2>/dev/null; }
logev() {   # step event agent attempt evidence
  [ -f "$run/log.tsv" ] || printf 'time\tstep\tevent\tagent\tmodel\tattempt\tevidence\n' > "$run/log.tsv"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(now)" "$1" "$2" "${3:--}" "$(col "$1" 5)" "${4:--}" "$(printf '%s' "${5:--}" | tr '\t\n\r' '   ')" >> "$run/log.tsv"
}

# --- what can run ---------------------------------------------------------------------------
# One pass over the step table and the marker names. Prints, in plan order (plan order is the
# priority: /plan puts the riskiest step first, so nothing re-sorts it):
#   R <id> <model> <size> <title>   ready now
#   G <id> <approver>               ready but behind a one-way door nobody approved yet
#   S <running> <failed> <refuted> <todo> <other-model> <failed ids> <refuted ids> <todo ids> <done>
engine() {
  ls -1 "$run" 2>/dev/null > "$tmp/state"
  awk -F'\t' -v want=",$1," -v sf="$tmp/state" '
    function ov(a, b) { if (a == b) return 1; if (a ~ /\/$/ && index(b, a) == 1) return 1; if (b ~ /\/$/ && index(a, b) == 1) return 1; return 0 }
    function clash(x, y,   xa, ya, i, j, nx, ny) {
      if (wr[x] == "-" || wr[y] == "-") return 0
      nx = split(wr[x], xa, ","); ny = split(wr[y], ya, ",")
      for (i = 1; i <= nx; i++) for (j = 1; j <= ny; j++) if (ov(xa[i], ya[j])) return 1
      return 0
    }
    function fin(x,   i, n, m) {
      if (!(x in par)) return 0
      if (par[x] == 0) return ((x, "done") in st)
      n = 0; m = 0
      for (i = 1; i <= N; i++) if (index(ids[i], x ".") == 1 && par[ids[i]] == 0) { n++; if (!((ids[i], "done") in st)) m++ }
      return n > 0 && m == 0
    }
    FILENAME == sf { k = $0; sub(/.*\./, "", k); i = $0; sub(/\.[^.]*$/, "", i); st[i, k] = 1; next }
    { ids[++N] = $1; par[$1] = $2; dep[$1] = $3; wr[$1] = $4; mo[$1] = $5; sz[$1] = $6; door[$1] = $7; ti[$1] = $8 }
    END {
      for (i = 1; i <= N; i++) { x = ids[i]; if (par[x] != 0) continue
        if ((x, "done") in st) { ndone++; continue }
        if ((x, "refuted") in st) { nref++; ref = ref " " x; continue }
        if ((x, "fail") in st) { nfail++; fl = fl " " x; continue }
        if ((x, "claim") in st) { fly[++nrun] = x; continue }
        ntodo++; todo = todo " " x
        ok = 1; nd = split(dep[x], ds, ",")
        for (j = 1; j <= nd; j++) if (ds[j] != "-" && ds[j] != "" && !fin(ds[j])) { ok = 0; break }
        for (j = 1; ok && j <= nrun; j++) if (clash(x, fly[j])) ok = 0
        if (!ok) continue
        if (want != ",," && index(want, "," mo[x] ",") == 0) { nother++; continue }
        if (door[x] ~ /^one-way/ && !((x, "approved") in st)) { a = door[x]; sub(/^one-way:/, "", a); print "G\t" x "\t" (a == "" ? "?" : a); continue }
        # Two ready steps may write the same path; both are listed, and the claim (under the
        # lock) is what refuses the second once the first is taken.
        print "R\t" x "\t" mo[x] "\t" sz[x] "\t" ti[x]
      }
      printf "S\t%d\t%d\t%d\t%d\t%d\t%s\t%s\t%s\t%d\n", nrun, nfail, nref, ntodo, nother, (fl == "" ? "-" : substr(fl, 2)), (ref == "" ? "-" : substr(ref, 2)), (todo == "" ? "-" : substr(todo, 2)), ndone
    }' "$tmp/state" "$tmp/steps"
}

# What `next` would answer, without claiming anything: the first ready id, a gate, or why not.
verdict() {
  awk -F'\t' '
    $1 == "R" && r == "" { r = $2 } $1 == "G" && g == "" { g = "GATE " $2 " " $3 } $1 == "S" { s = $0 }
    END {
      split(s, f, "\t")
      if (r != "") print "READY " r
      else if (g != "") print g
      else if (f[2] > 0 || f[6] > 0) print "WAIT"
      else if (f[5] == 0 && f[3] == 0 && f[4] == 0) print "ALL DONE"
      else { m = "BLOCKED"; if (f[9] != "-") m = m " " f[9]; m = m " (failed: " f[7] "; refuted: " f[8] ")"; print m }
    }' "$tmp/e"
}

case $cmd in
  waves)
    # Wave n holds the steps whose dependencies all sit in earlier waves, pushed one wave on
    # when an earlier step of the same wave writes the same path (they can never run together).
    awk -F'\t' '
      function ov(a, b) { if (a == b) return 1; if (a ~ /\/$/ && index(b, a) == 1) return 1; if (b ~ /\/$/ && index(a, b) == 1) return 1; return 0 }
      function clash(x, y,   xa, ya, i, j, nx, ny) {
        if (wr[x] == "-" || wr[y] == "-") return 0
        nx = split(wr[x], xa, ","); ny = split(wr[y], ya, ",")
        for (i = 1; i <= nx; i++) for (j = 1; j <= ny; j++) if (ov(xa[i], ya[j])) return 1
        return 0
      }
      { id[NR] = $1; par[NR] = $2; dep[NR] = $3; wr[NR] = $4; mo[NR] = $5; sz[NR] = $6; ti[NR] = $8; at[$1] = NR }
      END {
        for (i = 1; i <= NR; i++) if (!par[i]) {
          w = 1; n = split(dep[i], ds, ",")
          for (j = 1; j <= n; j++) {
            d = ds[j]; if (d == "" || d == "-" || !(d in at)) continue
            if (par[at[d]]) { for (k = 1; k <= NR; k++) if (index(id[k], d ".") == 1 && !par[k] && wave[k] + 1 > w) w = wave[k] + 1 }
            else if (wave[at[d]] + 1 > w) w = wave[at[d]] + 1
          }
          do { moved = 0; for (k = 1; k < i; k++) if (!par[k] && wave[k] == w && clash(i, k)) { w++; moved = 1; break } } while (moved)
          wave[i] = w; cnt[w]++; if (w > maxw) maxw = w; if (cnt[w] > widest) widest = cnt[w]
        }
        printf "wave\tstep\tmodel\tsize\twrites\ttitle\n"
        for (w = 1; w <= maxw; w++) for (i = 1; i <= NR; i++) if (!par[i] && wave[i] == w) printf "%d\t%s\t%s\t%s\t%s\t%s\n", w, id[i], mo[i], sz[i], wr[i], ti[i]
        printf "widest: %d\n", widest
      }' "$tmp/steps" ;;

  cost)
    # Size is the only cost signal a plan carries (S about 15 minutes, M about an hour of work).
    awk -F'\t' '
      $2 == 0 { m = $5; if (!(m in n)) ord[++k] = m; n[m]++; if ($6 == "M") M[m]++; else S[m]++; tn++; if ($6 == "M") tm++; else ts++ }
      END {
        printf "model\tsteps\tS\tM\n"
        split("sonnet opus fable", pref, " ")
        for (i = 1; i <= 3; i++) if (pref[i] in n) { printf "%s\t%d\t%d\t%d\n", pref[i], n[pref[i]], S[pref[i]], M[pref[i]]; shown[pref[i]] = 1 }
        for (i = 1; i <= k; i++) if (!(ord[i] in shown)) printf "%s\t%d\t%d\t%d\n", ord[i], n[ord[i]], S[ord[i]], M[ord[i]]
        printf "total\t%d\t%d\t%d\n", tn, ts, tm
      }' "$tmp/steps" ;;

  ready)
    need_fresh; engine "$3" > "$tmp/e"
    awk -F'\t' '$1 == "R" { print $2 "\t" $3 "\t" $4 "\t" $5 } $1 == "G" { print "GATE " $2 " " $3 }' "$tmp/e" ;;

  next)
    agent=$3 models=$4 max=
    [ -n "$agent" ] || { echo "usage: plan-run.sh next <PLAN.md> <agent> [models] [--max N]" >&2; exit 2; }
    # --max N is the swarm size: the dispatcher itself refuses to run more than N steps at once,
    # so the limit does not depend on every coordinator remembering to count.
    if [ "$models" = --max ]; then max=$5; models=; elif [ "$5" = --max ]; then max=$6; fi
    if [ "$4" = --max ] || [ "$5" = --max ]; then
      case $max in ''|0*|*[!0-9]*) die "--max needs a whole number above 0";; esac
    fi
    need_approved; lock; need_fresh; stamp
    engine "$models" > "$tmp/e"; v=$(verdict)
    case $v in
      READY\ *) id=${v#READY }
        # The S line counts the steps claimed and not yet reported; full means wait for a report.
        if [ -n "$max" ]; then
          running=$(awk -F'\t' '$1 == "S" { print $2 }' "$tmp/e")
          [ "$running" -lt "$max" ] || { echo "FULL $running/$max"; exit 0; }
        fi
        mkdir "$run/$id.claim" || die "step $id could not be claimed"
        printf '%s\n%s\n' "$agent" "$(now)" > "$run/$id.claim/by"
        logev "$id" claim "$agent" "$(( $(attempts "$id") + 1 ))" ""; echo "$id" ;;
      *) echo "$v" ;;
    esac ;;

  claim)
    id=$3 agent=$4; [ -n "$id" ] && [ -n "$agent" ] || { echo "usage: plan-run.sh claim <PLAN.md> <id> <agent>" >&2; exit 2; }
    need_leaf "$id"; need_approved; lock; need_fresh; stamp
    engine "" > "$tmp/e"
    if ! awk -F'\t' -v id="$id" '$1 == "R" && $2 == id { f = 1 } END { exit !f }' "$tmp/e"; then
      awk -F'\t' -v id="$id" '$1 == "G" && $2 == id { f = 1 } END { exit !f }' "$tmp/e" && die "step $id is a one-way door: the user approves it first (plan-run.sh approve)"
      [ -d "$run/$id.claim" ] && die "step $id is already claimed"
      [ -f "$run/$id.done" ] && die "step $id is already done"
      die "step $id is not ready: a dependency is unfinished, or a running step writes the same path (see status)"
    fi
    mkdir "$run/$id.claim" || die "step $id is already claimed"
    printf '%s\n%s\n' "$agent" "$(now)" > "$run/$id.claim/by"
    logev "$id" claim "$agent" "$(( $(attempts "$id") + 1 ))" ""; echo "$id" ;;

  done|fail|refuted)
    id=$3 ev=$4; [ -n "$ev" ] || { echo "usage: plan-run.sh $cmd <PLAN.md> <id> <evidence>" >&2; exit 2; }
    need_leaf "$id"; lock; need_fresh
    [ -d "$run/$id.claim" ] || die "step $id was never claimed"
    for m in done fail refuted; do [ -f "$run/$id.$m" ] && die "step $id is already marked $m; release it first"; done
    printf '%s\n%s\n' "$(now)" "$ev" > "$run/$id.$cmd"
    logev "$id" "$cmd" "$(claimer "$id")" "$(attempts "$id")" "$ev"
    case $cmd in done) echo "done $id";; fail) echo "failed $id";; refuted) echo "refuted $id: its dependants stay blocked until the plan is revised";; esac ;;

  release)
    id=$3; need_leaf "$id"; lock; need_fresh
    [ -f "$run/$id.done" ] && die "step $id is done; change the plan and run rebase to re-open it"
    n=$(attempts "$id")
    # Two attempts, then a person decides: the third try is rarely different from the second.
    [ "$n" -ge 2 ] && [ "$4" != --force ] && die "step $id has had $n attempts; a third needs --force and the user's yes"
    rm -rf "$run/$id.claim" "$run/$id.fail" "$run/$id.refuted"
    logev "$id" release - "$n" "${4:-}"; echo "released $id" ;;

  approve)
    id=$3 words=$4; [ -n "$words" ] || { echo "usage: plan-run.sh approve <PLAN.md> <id> \"<the user's words>\"" >&2; exit 2; }
    need_leaf "$id"
    case $(col "$id" 7) in one-way*) ;; *) die "step $id is not a one-way door";; esac
    lock; need_fresh; stamp
    printf '%s\n%s\n' "$(now)" "$words" > "$run/$id.approved"
    logev "$id" approve - - "$words"; echo "approved $id" ;;

  status)
    changed && echo "WARNING: the plan's steps changed since this run started; run rebase before going on"
    engine "" > "$tmp/e"
    while IFS="$(printf '\t')" read -r id par deps writes model size door title; do
      [ "$par" = 0 ] || continue
      if [ -f "$run/$id.done" ]; then st=done; elif [ -f "$run/$id.refuted" ]; then st=REFUTED
      elif [ -f "$run/$id.fail" ]; then st=FAILED; elif [ -d "$run/$id.claim" ]; then st="claimed by $(claimer "$id")"
      elif case $door in one-way*) [ ! -f "$run/$id.approved" ];; *) false;; esac; then st="todo, GATE (approver: ${door#one-way:})"
      else st=todo; fi
      printf '%s\t%s\t%s\t%s\n' "$id" "$model" "$st" "$title"
    done < "$tmp/steps"
    awk -F'\t' '$1 == "S" { printf "summary: %d done · %d running · %d failed · %d refuted · %d todo", $10, $2, $3, $4, $5 }' "$tmp/e"
    echo " · next: $(verdict)" ;;

  order)
    id=$3; [ -n "$id" ] || { echo "usage: plan-run.sh order <PLAN.md> <id>" >&2; exit 2; }
    need_leaf "$id"
    # The whole of what a fresh agent needs and nothing it does not: where to work, the goal,
    # the ground truth it relies on, the criteria and assumptions its step names, its parents,
    # what the steps before it found, what it must not touch, and how to finish.
    awk '{ sub(/\r$/, "") } 1' "$plan" > "$tmp/plan"
    block() { awk -v id="$1" '
      /^###+ / { h = $0; sub(/^#+ +/, "", h); n = h; sub(/[ \t].*$/, "", n); sub(/\.$/, "", n); on = (n == id) }
      /^## / { on = 0 } on' "$tmp/plan"; }
    section() { awk -v s="$1" '/^## / { p = (substr($0, 4) == s) } p' "$2"; }
    anc=; p=$id; while case $p in *.*) true;; *) false;; esac; do p=${p%.*}; anc="$p $anc"; done
    { for a in $anc; do block "$a"; done; block "$id"; } > "$tmp/mine"
    folder=$(header folder); def=$(resolve "$(header definition)"); brief=$(resolve "$(header brief)")
    echo "# Work order — step $id: $(col "$id" 8)"
    echo "- plan: $plan"
    echo "- project folder: ${folder:-NOT GIVEN in the plan header: ask the coordinator before touching anything}"
    echo "- model: $(col "$id" 5)"
    # A subagent has its own session id, so the helper cannot find the definition by itself: name the file and the id it is saved under.
    if [ -n "$def" ] && grep '^- Touches: ' "$tmp/mine" | grep -Eq "$(basename "$def" | sed 's/\./\\./g')|done/|definition"; then
      echo "- definition file: ${def:-none} (to change it: write the full new text to a file, then \`CLAUDE_CODE_SESSION_ID=$(basename "${def:-x}" .md) bash ~/.claude/hooks/harnessoperator/done-contract.sh save < <file>\`; keep every other line as it is)"
    fi
    echo "Work in the project folder; every relative path below is relative to it."
    echo
    section Goal "$tmp/plan"
    # A step with a Context line gets only the findings about the paths it names.
    ctx=$(grep -m1 '^- Context: ' "$tmp/mine" | grep -o '`[^`]*`' | tr -d '`' | sed 's/:[0-9][0-9,-]*$//; s#^\./##' | tr '\n' '|')
    if [ -n "$ctx" ]; then
      echo "## Current state (the findings about this step's Context)"
      section "Current state" "$tmp/plan" | awk -v c="$ctx" 'BEGIN { n = split(c, cs, "|") } /^- / { for (i = 1; i <= n; i++) if (cs[i] != "" && index($0, cs[i])) { print; next } }'
      echo
    else section "Current state" "$tmp/plan"; fi
    section Baseline "$tmp/plan"
    crit=$(grep -E '^- Covers: ' "$tmp/mine" | tr -c 'A-Za-z0-9' '\n' | grep -E '^C[0-9]+$' | sort -u)
    if [ -n "$crit" ]; then
      echo "## Criteria this step moves (from the definition of done)"
      if [ -f "$def" ]; then
        awk -v c="$(echo $crit)" 'BEGIN { n = split(c, cs, " "); for (i = 1; i <= n; i++) w[cs[i]] = 1 }
          { sub(/\r$/, "") }
          /^- \[[ x-]\] C[0-9]+/ { k = $0; sub(/^- \[[ x-]\] /, "", k); sub(/[^A-Za-z0-9].*/, "", k); on = (k in w); if (on) print; next }
          on && /^  / { print; next } { on = 0 }' "$def"
      else echo "- $(echo $crit) (definition not found at ${def:-an unnamed path}: ask the coordinator)"; fi
      echo
    fi
    asm=$(tr -c 'A-Za-z0-9' '\n' < "$tmp/mine" | grep -E '^A[0-9]+$' | sort -u)
    if [ -n "$asm" ]; then
      echo "## Assumptions this step names"
      section Assumptions "$tmp/plan" | awk -v c="$(echo $asm)" 'BEGIN { n = split(c, cs, " "); for (i = 1; i <= n; i++) w[cs[i]] = 1 }
        /^\| *id *\|/ || /^\|[-| ]+\|$/ { print; next } /^\| *A[0-9]+ *\|/ { k = $0; sub(/^\| */, "", k); sub(/ *\|.*/, "", k); if (k in w) print }'
      echo
    fi
    if [ -n "$anc" ]; then echo "## The parent steps this step belongs to"; for a in $anc; do block "$a"; done; echo; fi
    echo "## Your step"; block "$id"; echo
    deps=$(col "$id" 3); [ "$deps" = - ] && deps=
    if [ -n "$deps" ]; then
      echo "## What the steps it depends on reported"
      for d in $(echo "$deps" | tr ',' ' '); do
        if [ "$(col "$d" 2)" = 1 ]; then leaves=$(awk -F'\t' -v p="$d." 'index($1, p) == 1 && $2 == 0 { print $1 }' "$tmp/steps"); else leaves=$d; fi
        for l in $leaves; do
          if [ -f "$run/$l.done" ]; then echo "- step $l: done — $(sed -n '2,$p' "$run/$l.done" | tr '\n' ' ')"
          elif [ -f "$run/$l.refuted" ]; then echo "- step $l: REFUTED — $(sed -n '2,$p' "$run/$l.refuted" | tr '\n' ' ') (do not start: tell the coordinator)"
          else echo "- step $l: not finished (do not start: tell the coordinator)"; fi
        done
      done
      echo
    fi
    if [ -f "$brief" ] && grep -q "^## Don't touch" "$brief"; then section "Don't touch" "$brief"; echo; fi
    cat <<EOF
## Rules for this step
- Do only this step. The text above is the whole order; nothing else in the plan is yours.
- Write only the paths its Touches marks (write). Changing anything else is a failure, even a fix.
- Run its Check exactly as written and quote the output.
- In a git repo, once the Check passes, commit only your own paths: \`git add -- <paths>\` first (a new file is untracked and a bare commit of it fails), then \`git commit -m "step $id: <title>" -- <paths>\`. Never \`git commit -a\`. Retry once if the index is locked.
- Leave nothing untracked in the project folder: no scratch, log or output files (no \`err.txt\`, no \`> out.txt\`). Put them in a temp directory outside the project; the tree must be clean when you report.
- Stop after two identical failures: undo with the step's "If it fails" (your own commit only) and report.
- A spike that answers no-go is not done: report REFUTED with the evidence.
- If you took this step yourself with \`plan-run.sh next\`, record the result: \`plan-run.sh done|fail|refuted <PLAN.md> $id "<evidence>"\`.
- Report: first line PASS, FAIL or REFUTED; then the paths you changed, the Check and its output, the commit sha, what you verified and what you did not.
EOF
    ;;

  rebase)
    lock
    [ -f "$run/plan.sha" ] || { echo "nothing to rebase: no run has started"; exit 0; }
    step_hashes > "$tmp/new"; reopened=
    while IFS="$(printf '\t')" read -r sid h; do
      nh=$(awk -F'\t' -v id="$sid" '$1 == id { print $2 }' "$tmp/new")
      if [ "$nh" != "$h" ]; then
        for m in claim done fail refuted approved; do [ -e "$run/$sid.$m" ] && { rm -rf "$run/$sid.$m"; reopened="$reopened $sid"; }; done
      fi
    done < "$run/hashes"
    reopened=$(echo $reopened | tr ' ' '\n' | sort -u | tr '\n' ' '); reopened=${reopened% }
    steps_sha > "$run/plan.sha"; cp "$tmp/new" "$run/hashes"
    [ -f "$run/log.tsv" ] && printf '%s\t-\trebase\t-\t-\t-\tre-opened: %s\n' "$(now)" "${reopened:-none}" >> "$run/log.tsv"
    echo "rebased; re-opened: ${reopened:-none}" ;;

  *) echo "$usage" >&2; exit 2 ;;
esac
