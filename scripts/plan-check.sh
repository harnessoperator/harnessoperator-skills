#!/usr/bin/env bash
# harnessoperator-skills — the deterministic half of /plan's quality gate, and the source of
# /prepare's needs list.
#
# Usage: plan-check.sh check <PLAN.md> [contract.md]   print every defect; exit 1 if any
#        plan-check.sh needs <PLAN.md>                 print the merged needs, one per line
#
# Why a script: a plan is only as good as its weakest step, and a model reviewing its own
# plan grades on a curve. The things that make a step carry-out-able cold (every field
# present, a check that can fail, an approver on every one-way door, no step that depends on
# a later one, every criterion covered) are all mechanical, so they are checked mechanically,
# and the model's review time goes to the things only a reader can judge. The same parse
# gives /prepare its list, so the needs it gathers are exactly the needs the plan declared.
#
# Plan shape it reads (see commands/plan.md): "## Section" headings, steps as "### 1. Title"
# and "#### 1.1 Title" under "## Steps", fields as "- Name: value" lines, with indented lines
# continuing the field above. Needs bash and a POSIX awk (BSD awk is enough: no gawk-isms).

mode=$1 plan=$2 contract=$3
[ -f "$plan" ] || { echo "usage: plan-check.sh check|needs <PLAN.md> [contract.md]" >&2; exit 2; }
case $mode in check|needs|steps) ;; *) echo "usage: plan-check.sh check|needs|steps <PLAN.md> [contract.md]" >&2; exit 2;; esac

awk -v mode="$mode" -v contract="$contract" '
function bad(msg) { print "PLAN: " msg; n_bad++ }
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
function words(s,   a) { return split(trim(s), a, /[ \t]+/) }
# A field value is complete only once its indented continuation lines are joined, so the
# fields are stored when the next field or step starts, not when the line is read.
function flush() { if (cur_id != "" && cur_f != "") val[cur_id, cur_f] = trim(buf); cur_f = ""; buf = "" }

BEGIN {
  FIELDS = "|What|For the AI|Why|Touches|Needs|Depends on|Produces|Check|Edge cases|If it fails|Door|Covers|Size|Complexity|Model|"
  LEAF   = "What|For the AI|Why|Touches|Needs|Depends on|Produces|Check|Edge cases|If it fails|Door|Covers|Size|Complexity|Model"
  PARENT = "What|Why|Check|Door|Covers"
  SECTIONS = "Goal|Premise check|Current state|Baseline|Assumptions|Steps|Coverage|Pre-mortem|Rejected|Out of scope|History"
  # Words that stand in for a measurement. A check or edge case containing one cannot fail.
  VAGUE = "works well|work well|properly|correctly|as needed|as appropriate|appropriate|robust|good enough|make sure it works|should work|nice and|user-friendly|etc."
  nv = split(VAGUE, vague, "|")
}

/^## / { flush(); cur_id = ""; sect = trim(substr($0, 4)); seen[sect] = 1; insteps = (sect == "Steps"); next }

# A step heading: "### 1. Title" or "#### 1.1 Title" (only counted under "## Steps").
insteps && /^###+ / {
  flush()
  h = $0; sub(/^#+ +/, "", h); id = h; sub(/[ \t].*$/, "", id); sub(/\.$/, "", id)
  if (id !~ /^[0-9]+(\.[0-9]+)*$/) { bad("line " NR ": step heading has no number: " $0); cur_id = ""; next }
  if (id in pos) bad("step " id " appears twice")
  order[++nsteps] = id; pos[id] = nsteps; line[id] = NR
  title[id] = trim(substr(h, length(id) + 1)); sub(/^\.? */, "", title[id])
  cur_id = id; next
}

# Plan-level tables and bullets that the checks below read.
sect == "Assumptions" && /^\| *A[0-9]+ *\|/ { n_assume++; if ($0 !~ /(open|verified|refuted)/) bad("assumption row has no status (open, verified or refuted): " $0) }
sect == "Pre-mortem" && /^- / {
  n_pre++
  if (tolower($0) !~ /signal:/) bad("pre-mortem line has no \"signal:\" (the early sign): " $0)
  if (tolower($0) !~ /step:/)   bad("pre-mortem line has no \"step:\" (where it is handled): " $0)
  pm_line[n_pre] = $0
}
sect == "Coverage" && /^\|/ { cov_text = cov_text " " $0 }

cur_id != "" {
  if (substr($0, 1, 2) == "- ") {
    rest = substr($0, 3); k = index(rest, ": ")
    if (k > 0) {
      name = substr(rest, 1, k - 1)
      if (index(FIELDS, "|" name "|") > 0) { flush(); cur_f = name; buf = substr(rest, k + 2); seenf[cur_id, name] = 1; next }
    }
  }
  if (cur_f != "" && ($0 ~ /^  / || $0 ~ /^\t/)) buf = buf " " trim($0)
  next
}

END {
  flush()
  if (nsteps == 0) { bad("no steps found under \"## Steps\" (a step is \"### 1. Title\")"); }

  # One tab-separated line per step for plan-run.sh: id, is-parent, depends, files it
  # writes, model, size, title. Files come from Touches items marked "(write": a step is
  # only held back by another step when both write the same path.
  if (mode == "steps") {
    for (i = 1; i <= nsteps; i++) {
      id = order[i]; par = (i < nsteps && index(order[i + 1], id ".") == 1) ? 1 : 0
      dv = tolower(val[id, "Depends on"]); gsub(/[ ;]+/, ",", dv); gsub(/,+/, ",", dv); if (dv ~ /^none/) dv = ""
      w = ""; m = split(val[id, "Touches"], tt, / · /)
      for (j = 1; j <= m; j++) {
        if (tolower(tt[j]) !~ /\(write/) continue
        s = tt[j]; a = index(s, "`"); if (a == 0) continue
        s = substr(s, a + 1); b = index(s, "`"); if (b == 0) continue
        w = w (w == "" ? "" : ",") substr(s, 1, b - 1)
      }
      md = tolower(val[id, "Model"]); sub(/ .*/, "", md)
      printf "%s\t%d\t%s\t%s\t%s\t%s\t%s\n", id, par, (dv == "" ? "-" : dv), (w == "" ? "-" : w), (md == "" ? "-" : md), (val[id, "Size"] == "" ? "-" : substr(val[id, "Size"], 1, 1)), title[id]
    }
    exit 0
  }

  if (mode == "needs") {
    for (i = 1; i <= nsteps; i++) {
      id = order[i]
      if (!((id, "Needs") in val)) continue
      m = split(val[id, "Needs"], items, / · /)
      for (j = 1; j <= m; j++) {
        it = trim(items[j]); sub(/ *\(.*$/, "", it)   # drop a trailing "(note)" so duplicates merge
        if (it == "" || tolower(it) == "none" || tolower(it) ~ /: *none$/) continue
        usedby[it] = (it in usedby) ? usedby[it] ", " id : id
        if (!(it in first)) { first[it] = ++nn; name_at[nn] = it }
      }
    }
    for (j = 1; j <= nn; j++) print name_at[j] "\t" usedby[name_at[j]]
    exit 0
  }

  # --- plan-level -----------------------------------------------------------------------
  ns = split(SECTIONS, secs, "|")
  for (i = 1; i <= ns; i++) if (!(secs[i] in seen)) bad("missing section \"## " secs[i] "\"")
  if (n_assume < 1) bad("\"## Assumptions\" has no row (| A1 | assumption | verify by | cost | open |)")
  if (n_pre < 5)    bad("\"## Pre-mortem\" has " n_pre + 0 " lines; it needs at least 5 ways this plan could have failed")

  # --- step-level -----------------------------------------------------------------------
  for (i = 1; i <= nsteps; i++) {
    id = order[i]; prefix = id "."
    parent = (i < nsteps && index(order[i + 1], prefix) == 1)
    want = parent ? PARENT : LEAF
    nw = split(want, wf, "|")
    for (j = 1; j <= nw; j++) {
      f = wf[j]
      if (!((id, f) in seenf)) bad("step " id " (" title[id] "): missing \"" f "\"")
      else if (val[id, f] == "") bad("step " id ": \"" f "\" is empty")
      else if (val[id, f] ~ /TODO|TBD|lorem|…/) bad("step " id ": \"" f "\" is a placeholder")
    }
    if (!parent && ((id, "Size") in val)) {
      sz = substr(val[id, "Size"], 1, 1)
      if (sz != "S" && sz != "M" && sz != "L") bad("step " id ": Size must start with S, M or L")
      if (sz == "L") bad("step " id ": Size L is too big for a leaf; split it")
    }
    if (!parent && ((id, "Complexity") in val) && ((id, "Model") in val)) {
      cx = tolower(val[id, "Complexity"]); md = tolower(val[id, "Model"])
      cl = (cx ~ /^low/) ? "low" : (cx ~ /^medium/) ? "medium" : (cx ~ /^high/) ? "high" : (cx ~ /^extreme/) ? "extreme" : ""
      ml = (md ~ /^sonnet/) ? "sonnet" : (md ~ /^opus/) ? "opus" : (md ~ /^fable/) ? "fable" : ""
      if (cl == "") bad("step " id ": Complexity must start with low, medium, high or extreme")
      if (ml == "") bad("step " id ": Model must start with Sonnet, Opus or Fable")
      # The cheapest model that can pass the step'"'"'s check; escalate only for a stated reason.
      if (cl != "" && ml != "" && !((cl == "low" && ml == "sonnet") || (cl == "medium" && ml != "fable") || (cl == "high" && ml != "sonnet") || (cl == "extreme" && ml == "fable")))
        bad("step " id ": " ml " does not fit " cl " complexity (low: sonnet; medium: sonnet or opus; high: opus or fable; extreme: fable)")
      if (index(cx, " — ") == 0 && index(cx, " - ") == 0) bad("step " id ": Complexity gives no reason (low — <why>)")
      if (index(md, " — ") == 0 && index(md, " - ") == 0) bad("step " id ": Model gives no reason (Sonnet 5.5 — <why>)")
    }
    if (((id, "For the AI") in val) && !parent && words(val[id, "For the AI"]) < 15)
      bad("step " id ": \"For the AI\" is under 15 words; a fresh agent could not carry it out")

    if ((id, "Check") in val) {
      c = val[id, "Check"]; lc = tolower(c)
      if (index(lc, "expect") == 0) bad("step " id ": Check names no expected result (write: `cmd` -> expect <result>)")
      if (!parent && index(lc, "today:") == 0) bad("step " id ": Check says nothing about what it shows today (write: today: <result>, or today: n/a, new)")
      if (index(c, "`") == 0 && index(lc, "look:") == 0 && index(lc, "http") == 0) bad("step " id ": Check is neither a command in backticks, a URL, nor a \"look:\"")
    }
    for (j = 1; j <= nv; j++) {
      split("Check|Edge cases", vf, "|")
      for (q = 1; q <= 2; q++) if (((id, vf[q]) in val) && index(tolower(val[id, vf[q]]), vague[j]) > 0)
        bad("step " id ": \"" vf[q] "\" says \"" vague[j] "\", which cannot fail; give a number, a value or a command")
    }
    if ((id, "Edge cases") in val && !parent) {
      if (index(val[id, "Edge cases"], "→") == 0 && index(val[id, "Edge cases"], "->") == 0 && tolower(val[id, "Edge cases"]) !~ /^none/)
        bad("step " id ": Edge cases must be \"input -> result\" pairs, or \"none: <why>\"")
    }
    if ((id, "Door") in val) {
      d = val[id, "Door"]
      if (d !~ /^(two-way|one-way)/) bad("step " id ": Door must start with two-way or one-way")
      if (d ~ /^one-way/ && d !~ /approver: *[A-Za-z]/) bad("step " id ": one-way door names no approver (one-way (approver: ...))")
    }
    if (((id, "Needs") in val) && !parent) {
      m = split(val[id, "Needs"], items, / · /)
      for (j = 1; j <= m; j++) {
        it = trim(items[j]); lit = tolower(it)
        if (lit == "none" || lit ~ /^none /) continue
        if (lit !~ /^(info|access|files|tools|environment|approvals|time): *[^ ]/) bad("step " id ": need \"" it "\" does not start with a kind (info, access, files, tools, environment, approvals, time)")
      }
    }
    if ((id, "Depends on") in val) {
      dv = val[id, "Depends on"]
      if (tolower(dv) !~ /^none/) {
        m = split(dv, ds, /[ ,;]+/)
        for (j = 1; j <= m; j++) {
          dd = ds[j]; if (dd == "") continue
          if (!(dd in pos))             bad("step " id ": depends on " dd ", which does not exist")
          else if (pos[dd] >= pos[id])  bad("step " id ": depends on " dd ", which comes later; reorder (this also rules out cycles)")
        }
      }
    }
    if ((id, "Covers") in val) {
      m = split(val[id, "Covers"], cs, /[ ,;]+/)
      for (j = 1; j <= m; j++) if (cs[j] ~ /^C[0-9]+$/) { covered[cs[j]] = covered[cs[j]] " " id; mentioned[cs[j]] = 1 }
    }
  }

  # --- against the definition of done ---------------------------------------------------
  if (contract != "") {
    while ((getline ln < contract) > 0)
      if (match(ln, /^- \[[ x-]\] C[0-9]+ /)) { cid = substr(ln, RSTART + 6, RLENGTH - 7); crit[cid] = 1; ncrit++ }
    close(contract)
    if (ncrit == 0) bad("no criteria (- [ ] C1 ...) found in " contract)
    for (cid in crit) if (!(cid in covered)) bad("criterion " cid " is covered by no step")
    for (cid in mentioned) if (!(cid in crit)) bad("a step covers " cid ", which the definition does not have")
    for (cid in crit) if (index(cov_text, cid) == 0) bad("\"## Coverage\" does not list " cid)
  }

  # Pre-mortem lines must point at real steps.
  for (i = 1; i <= n_pre; i++) {
    t = pm_line[i]; if (match(tolower(t), /step: *[0-9]+(\.[0-9]+)*/)) { s = substr(tolower(t), RSTART, RLENGTH); sub(/step: */, "", s); if (!(s in pos)) bad("pre-mortem points at step " s ", which does not exist") }
  }

  if (n_bad > 0) { print n_bad " defect(s)"; exit 1 }
  print "plan ok: " nsteps " steps"
}
' "$plan"
