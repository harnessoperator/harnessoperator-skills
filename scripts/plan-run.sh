#!/usr/bin/env bash
# harnessoperator-skills — hands out the steps of an approved plan to any number of agents.
#
# Usage: plan-run.sh waves  <PLAN.md>                    the plan's batches, model and files per step
#        plan-run.sh ready  <PLAN.md> [models]           steps that can start now (models: sonnet,opus)
#        plan-run.sh next   <PLAN.md> <agent> [models]   claim the first ready step; prints its id
#        plan-run.sh claim  <PLAN.md> <id> <agent>       claim one named step
#        plan-run.sh done   <PLAN.md> <id> <evidence>    record a finished step
#        plan-run.sh fail   <PLAN.md> <id> <reason>      record a step that stopped
#        plan-run.sh release <PLAN.md> <id>              give a claimed step back (a crashed agent)
#        plan-run.sh status <PLAN.md>                    every step and where it stands
#        plan-run.sh order  <PLAN.md> <id>               the work order: header plus that step, for an agent
#
# Why this exists: a plan that works for one agent must work unchanged for two or twenty.
# Dependencies fix the order, written files fix what may not run together, and nothing else
# is assumed, so a swarm of any size takes whatever is ready and never two things that
# collide. State is one folder of marker files next to the plan (PLAN.run/); a claim is
# `mkdir`, which is atomic on every filesystem, so two agents can never hold the same step.
# Needs bash and the sibling plan-check.sh. Tests: bash tests/test-checkpoint.sh

here=$(cd "$(dirname "$0")" && pwd)
cmd=$1 plan=$2
[ -f "$plan" ] || { echo "usage: plan-run.sh waves|ready|next|claim|done|fail|release|status|order <PLAN.md> ..." >&2; exit 2; }
run="${plan%.md}.run"; mkdir -p "$run"

steps() { bash "$here/plan-check.sh" steps "$plan"; }

# Several agents call this at once, so the decision (is it ready, does it collide, claim it)
# happens under one lock. A lock older than 30 s belongs to a dead process and is removed.
lock() {
  i=0
  while ! mkdir "$run/.lock" 2>/dev/null; do
    i=$((i + 1))
    if [ -d "$run/.lock" ] && [ -n "$(find "$run/.lock" -maxdepth 0 -mmin +1 2>/dev/null)" ]; then rmdir "$run/.lock" 2>/dev/null; fi
    [ $i -gt 200 ] && { echo "plan-run: could not take the lock" >&2; exit 3; }
    sleep 0.05
  done
  trap 'rmdir "$run/.lock" 2>/dev/null' EXIT
}

# A step is finished when its marker exists; a parent when every leaf under it is.
finished() {
  [ -f "$run/$1.done" ] && return 0
  isparent=$(steps | awk -F'\t' -v id="$1" '$1 == id { print $2 }')
  [ "$isparent" = 1 ] || return 1
  steps | awk -F'\t' -v id="$1" -v run="$run" '
    index($1, id ".") == 1 && $2 == 0 { n++; if ((getline x < (run "/" $1 ".done")) < 0) miss++; else close(run "/" $1 ".done") }
    END { exit (n > 0 && miss == 0) ? 0 : 1 }'
}

# Prints the leaf ids that can start now, in priority order: bigger steps first (they
# set the pace), then plan order. Ready = not claimed, every dependency finished, and none
# of its written files is being written by a claimed, unfinished step.
ready() {
  want=$1   # optional comma list of models
  inflight=""
  for c in "$run"/*.claim; do
    [ -d "$c" ] || continue; cid=$(basename "$c" .claim)
    [ -f "$run/$cid.done" ] || [ -f "$run/$cid.fail" ] || inflight="$inflight $cid"
  done
  steps | while IFS="$(printf '\t')" read -r id par deps writes model size title; do
    [ "$deps" = - ] && deps=; [ "$writes" = - ] && writes=
    [ "$par" = 0 ] || continue
    [ -d "$run/$id.claim" ] || [ -f "$run/$id.done" ] || [ -f "$run/$id.fail" ] && continue
    if [ -n "$want" ]; then case ",$want," in *",$model,"*) ;; *) continue;; esac; fi
    ok=1; for d in $(echo "$deps" | tr ',' ' '); do finished "$d" || { ok=0; break; }; done
    [ $ok = 1 ] || continue
    for f in $inflight; do
      fw=$(steps | awk -F'\t' -v id="$f" '$1 == id { print $4 }')
      for a in $(echo "$writes" | tr ',' ' '); do
        case ",$fw," in *",$a,"*) ok=0;; esac
      done
    done
    [ $ok = 1 ] || continue
    rank=2; [ "$size" = M ] && rank=1
    printf '%s\t%s\t%s\t%s\t%s\n' "$rank" "$id" "$model" "$size" "$title"
  done | sort -s -t "$(printf '\t')" -k1,1n | cut -f2-
}

case $cmd in
  waves)
    # Wave n holds the steps whose dependencies are all in waves before n.
    steps | awk -F'\t' '
      { id[NR] = $1; par[NR] = $2; dep[NR] = $3; wr[NR] = $4; mo[NR] = $5; sz[NR] = $6; ti[NR] = $7; at[$1] = NR }
      END {
        for (i = 1; i <= NR; i++) if (!par[i]) {
          w = 1; n = split(dep[i], ds, ",")
          for (j = 1; j <= n; j++) {
            d = ds[j]; if (d == "") continue
            if (d in at && par[at[d]]) { for (k = 1; k <= NR; k++) if (index(id[k], d ".") == 1 && !par[k] && wave[k] + 1 > w) w = wave[k] + 1 }
            else if (d in at && wave[at[d]] + 1 > w) w = wave[at[d]] + 1
          }
          wave[i] = w; if (w > maxw) maxw = w
        }
        printf "wave\tstep\tmodel\tsize\twrites\ttitle\n"
        for (w = 1; w <= maxw; w++) for (i = 1; i <= NR; i++) if (!par[i] && wave[i] == w) printf "%d\t%s\t%s\t%s\t%s\t%s\n", w, id[i], mo[i], sz[i], (wr[i] == "" ? "-" : wr[i]), ti[i]
      }' ;;
  ready) ready "$3" ;;
  claim)
    id=$3 agent=$4; [ -n "$id" ] && [ -n "$agent" ] || { echo "usage: plan-run.sh claim <PLAN.md> <id> <agent>" >&2; exit 2; }
    lock
    mkdir "$run/$id.claim" 2>/dev/null || { echo "plan-run: step $id is already claimed" >&2; exit 1; }
    printf '%s\n%s\n' "$agent" "$(date +%FT%T)" > "$run/$id.claim/by"; echo "$id" ;;
  next)
    agent=$3; [ -n "$agent" ] || { echo "usage: plan-run.sh next <PLAN.md> <agent> [models]" >&2; exit 2; }
    lock
    id=$(ready "$4" | head -1 | cut -f1)
    if [ -z "$id" ]; then
      left=$(steps | awk -F'\t' -v run="$run" '$2 == 0 { if ((getline x < (run "/" $1 ".done")) < 0) n++; else close(run "/" $1 ".done") } END { print n + 0 }')
      [ "$left" = 0 ] && echo "ALL DONE" || echo "WAIT"   # WAIT: unfinished steps exist but none is ready yet
      exit 0
    fi
    mkdir "$run/$id.claim" && printf '%s\n%s\n' "$agent" "$(date +%FT%T)" > "$run/$id.claim/by"; echo "$id" ;;
  done)  [ -d "$run/$3.claim" ] || { echo "plan-run: step $3 was never claimed" >&2; exit 1; }
         printf '%s\n%s\n' "$(date +%FT%T)" "$4" > "$run/$3.done"; echo "done $3" ;;
  fail)  printf '%s\n%s\n' "$(date +%FT%T)" "$4" > "$run/$3.fail"; echo "failed $3" ;;
  release) lock; rm -rf "$run/$3.claim" "$run/$3.fail"; echo "released $3" ;;
  status)
    steps | while IFS="$(printf '\t')" read -r id par deps writes model size title; do
      [ "$deps" = - ] && deps=; [ "$writes" = - ] && writes=
      [ "$par" = 0 ] || continue
      if [ -f "$run/$id.done" ]; then st=done; elif [ -f "$run/$id.fail" ]; then st=FAILED
      elif [ -d "$run/$id.claim" ]; then st="claimed by $(head -1 "$run/$id.claim/by")"; else st=todo; fi
      printf '%s\t%s\t%s\t%s\n' "$id" "$model" "$st" "$title"
    done ;;
  order)
    id=$3; [ -n "$id" ] || { echo "usage: plan-run.sh order <PLAN.md> <id>" >&2; exit 2; }
    # Header sections give the agent the goal and the ground truth; its own step is the order.
    awk '/^## (Goal|Current state|Baseline)/ { p = 1 } /^## (Assumptions|Steps)/ { p = 0 } p' "$plan"
    awk -v id="$id" '
      /^###+ / { h = $0; sub(/^#+ +/, "", h); n = h; sub(/[ \t].*$/, "", n); sub(/\.$/, "", n); on = (n == id) }
      /^## / { on = 0 }
      on' "$plan" ;;
  *) echo "usage: plan-run.sh waves|ready|next|claim|done|fail|release|status|order <PLAN.md> ..." >&2; exit 2 ;;
esac
