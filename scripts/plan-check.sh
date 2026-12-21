#!/usr/bin/env bash
# harnessoperator-skills — the deterministic half of /plan's quality gate, and the source of
# /prepare's needs list and of plan-run.sh's step table.
#
# Usage: plan-check.sh check <PLAN.md> [contract.md | --no-contract]   print every defect; exit 1 if any
#        plan-check.sh needs <PLAN.md>    print the merged needs: need, steps that use it[, produced by]
#        plan-check.sh steps <PLAN.md>    one tab-separated row per step, for plan-run.sh
#        plan-check.sh models             the current model names, one per line
#
# Why a script: a plan is only as good as its weakest step, and a model reviewing its own
# plan grades on a curve. The things that make a step carry-out-able cold (every field
# present, a check that can fail, an approver on every one-way door, no step that depends on
# a later one or on its own parent, every criterion covered by real work) are all mechanical,
# so they are checked mechanically, and the model's review time goes to the things only a
# reader can judge. The same parse gives /prepare its list and the dispatcher its table, so
# the three can never disagree about what the plan says.
#
# Plan shape it reads (see commands/plan.md): a header of "- key: value" lines, "## Section"
# headings, steps as "### 1. Title" and "#### 1.1 Title" under "## Steps", fields as
# "- Name: value" lines (bold "- **Name:** value" is accepted too), with indented lines
# continuing the field above. CRLF files are read as LF. Needs bash and a POSIX awk (BSD awk
# is enough: no gawk-isms).

# The one place model names live. A family (the first word, lowercased) is what the rules and
# the dispatcher use; the full name is what plans write. A new release is a one-line change.
MODELS="Sonnet 5.5|Opus 5.5|Fable 5.2"

mode=$1 plan=$2 contract=$3
if [ "$mode" = models ]; then echo "$MODELS" | tr '|' '\n'; exit 0; fi
usage="usage: plan-check.sh check|needs|steps <PLAN.md> [contract.md | --no-contract] · plan-check.sh models"
[ -f "$plan" ] || { echo "$usage" >&2; exit 2; }
case $mode in check|needs|steps) ;; *) echo "$usage" >&2; exit 2;; esac
nocontract=0; [ "$contract" = --no-contract ] && { nocontract=1; contract=; }

awk -v mode="$mode" -v contract="$contract" -v nocontract="$nocontract" -v models="$MODELS" \
    -v plandir="$(cd "$(dirname "$plan")" && pwd)" -v home="$HOME" '
function bad(msg) { print "PLAN: " msg; n_bad++ }
function warn(msg) { print "PLAN WARN: " msg; n_warn++ }
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
function words(s,   a) { return split(trim(s), a, /[ \t]+/) }
# A field value is complete only once its indented continuation lines are joined, so the
# fields are stored when the next field or step starts, not when the line is read.
function flush() { if (cur_id != "" && cur_f != "") val[cur_id, cur_f] = trim(buf); cur_f = ""; buf = "" }
# The first backticked token of s, without a leading "./" (so `./a` and `a` are one path).
function tick(s,   a, b) { a = index(s, "`"); if (a == 0) return ""; s = substr(s, a + 1); b = index(s, "`"); if (b == 0) return ""; s = substr(s, 1, b - 1); sub(/^\.\//, "", s); return s }
function nticks(s) { return gsub(/`/, "`", s) }
# Two written paths collide when they are equal, or one is a folder (ends in "/") holding the other.
function overlap(a, b) { if (a == b) return 1; if (a ~ /\/$/ && index(b, a) == 1) return 1; if (b ~ /\/$/ && index(a, b) == 1) return 1; return 0 }
function writes_overlap(x, y,   xa, ya, i, j, nx, ny) {
  nx = split(wr[x], xa, ","); ny = split(wr[y], ya, ",")
  for (i = 1; i <= nx; i++) for (j = 1; j <= ny; j++) if (xa[i] != "" && overlap(xa[i], ya[j])) return xa[i]
  return ""
}
# Dependencies a leaf really has: its own plus those written on any of its parents, since a
# parent cannot start, so its "Depends on" can only mean "before any of my steps".
function effdeps(id,   p, d, out) {
  out = deplist(id); p = id
  while (sub(/\.[0-9]+$/, "", p)) { d = deplist(p); if (d != "") out = out (out == "" ? "" : ",") d }
  return out
}
function deplist(id,   dv) {
  dv = tolower(val[id, "Depends on"]); if (dv ~ /^none/) return ""
  gsub(/[ ;]+/, ",", dv); gsub(/,+/, ",", dv); sub(/^,/, "", dv); sub(/,$/, "", dv); return dv
}

BEGIN {
  FIELDS = "|What|For the AI|Why|Touches|Needs|Depends on|Produces|Check|Edge cases|If it fails|Door|Covers|Size|Complexity|Model|Context|"
  LEAF   = "What|For the AI|Why|Touches|Needs|Depends on|Produces|Check|Edge cases|If it fails|Door|Covers|Size|Complexity|Model"
  PARENT = "What|Why|Check|Door|Covers"
  SECTIONS = "Goal|Premise check|Current state|Baseline|Assumptions|Steps|Coverage|Pre-mortem|Rejected|Out of scope|History"
  # Words that stand in for a measurement. A check or edge case containing one cannot fail.
  VAGUE = "works well|work well|properly|correctly|as needed|as appropriate|appropriate|robust|good enough|make sure it works|should work|nice and|user-friendly|etc."
  nv = split(VAGUE, vague, "|")
  nm = split(models, mname, "|")
  for (i = 1; i <= nm; i++) { f = tolower(mname[i]); sub(/ .*/, "", f); mfam[f] = mname[i] }
  insect = 0
}

{ sub(/\r$/, "") }
# Bold field names, as some renderings of the field list print them.
/^- \*\*[A-Za-z][A-Za-z ]*(:\*\*|\*\*:) / { sub(/^- \*\*/, "- "); sub(/(:\*\*|\*\*:) /, ": ") }

!insect && /^- [a-z]+: / { k = substr($0, 3); c = index(k, ": "); hdr[substr(k, 1, c - 1)] = trim(substr(k, c + 2)) }

/^## / { flush(); cur_id = ""; insect = 1; sect = trim(substr($0, 4)); seen[sect] = 1; insteps = (sect == "Steps"); next }
insect && !insteps && trim($0) != "" { content[sect]++ }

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
sect == "Assumptions" && /^\| *A[0-9]+ *\|/ {
  n_assume++
  # The status is the last cell; a word like "open" elsewhere in the row proves nothing.
  nc = split($0, cell, "|"); st = ""; for (q = nc; q >= 1; q--) if (trim(cell[q]) != "") { st = tolower(trim(cell[q])); break }
  if (st !~ /^(open|verified|refuted)/) bad("assumption row has no status (open, verified or refuted) in its last column: " $0)
}
sect == "Pre-mortem" && /^- / {
  n_pre++; lc = tolower(trim($0))
  if (lc !~ /signal:/) bad("pre-mortem line has no \"signal:\" (the early sign): " $0)
  if (lc !~ /step:/)   bad("pre-mortem line has no \"step:\" (where it is handled): " $0)
  if (lc in pm_seen) bad("pre-mortem line repeats an earlier one: " $0)
  pm_seen[lc] = 1; pm_line[n_pre] = $0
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

  # Per step: is it a parent, which paths it writes, which of them it creates.
  for (i = 1; i <= nsteps; i++) {
    id = order[i]; ispar[id] = (i < nsteps && index(order[i + 1], id ".") == 1) ? 1 : 0
    w = ""; nw_ = ""; m = split(val[id, "Touches"], tt, / · /)
    for (j = 1; j <= m; j++) {
      if (tolower(tt[j]) !~ /\(write/) continue
      p = tick(tt[j]); if (p == "") continue
      w = w (w == "" ? "" : ",") p
      if (tolower(tt[j]) ~ /\(write[^)]*new/) nw_ = nw_ (nw_ == "" ? "" : ",") p
    }
    wr[id] = w; created[id] = nw_
  }

  # One tab-separated line per step for plan-run.sh: id, is-parent, effective depends, files
  # it writes, model family, size, door, title. A step is only held back by another step when
  # both write the same path; a one-way door is held until someone approves it.
  if (mode == "steps") {
    for (i = 1; i <= nsteps; i++) {
      id = order[i]; dv = ispar[id] ? deplist(id) : effdeps(id)
      md = tolower(val[id, "Model"]); sub(/ .*/, "", md)
      sz = val[id, "Size"]; sub(/[ \t(,;].*/, "", sz)
      dr = val[id, "Door"]; door = "-"
      if (dr ~ /^one-way/) { door = "one-way:"; if (match(dr, /approver: *[^)]*/)) { a = substr(dr, RSTART, RLENGTH); sub(/approver: */, "", a); door = door trim(a) } }
      else if (dr ~ /^two-way/) door = "two-way"
      printf "%s\t%d\t%s\t%s\t%s\t%s\t%s\t%s\n", id, ispar[id], (dv == "" ? "-" : dv), (wr[id] == "" ? "-" : wr[id]), (md == "" ? "-" : md), (sz == "" ? "-" : sz), door, title[id]
    }
    exit 0
  }

  if (mode == "needs") {
    for (i = 1; i <= nsteps; i++) {
      id = order[i]
      if (!((id, "Needs") in val)) continue
      m = split(val[id, "Needs"], items, / · /)
      for (j = 1; j <= m; j++) {
        it = trim(items[j]); if (it == "" || tolower(it) == "none" || tolower(it) ~ /^none[ :]/) continue
        kind = ""; rest = it; c = index(it, ":")
        if (c > 0) { kind = tolower(trim(substr(it, 1, c - 1))); rest = trim(substr(it, c + 1)) }
        if (tolower(rest) ~ /^none/) continue
        # "files: `a`, `b`" is two needs; split it so each merges with its own kind.
        np = 1; part[1] = rest
        if ((kind == "files" || kind == "tools") && rest ~ /`[^`]*` *, *`/) np = split(rest, part, / *, */)
        for (q = 1; q <= np; q++) {
          p = trim(part[q]); sub(/ *\([^()]*\)$/, "", p)   # a trailing "(note)" only
          if (p == "") continue
          disp = (kind == "" ? p : kind ": " p)
          key = tick(p); key = (key == "" ? tolower(disp) : kind ":" key)
          # `index.html` and `site/index.html` are one file seen from two folders: merge them.
          tk = tick(p); if (tk != "" && !(key in first)) for (q2 = 1; q2 <= nn; q2++) if (kind_at[q2] == kind && tok_at[q2] != "") {
            a = tok_at[q2]; b = tk; if (length(a) < length(b)) { a = tk; b = tok_at[q2] }
            if (substr(a, length(a) - length(b)) == "/" b) { key = key_at[q2]; break }
          }
          if (!(key in first)) { first[key] = ++nn; key_at[nn] = key; name_at[nn] = disp; kind_at[nn] = kind; tok_at[nn] = tick(p) }
          if (index(" " usedby[key] ",", " " id ",") == 0) usedby[key] = (usedby[key] == "" ? id : usedby[key] ", " id)
        }
      }
    }
    for (j = 1; j <= nn; j++) {
      prod = ""
      # A file a step creates is not something to gather: it is produced by that step.
      if (kind_at[j] == "files" && tok_at[j] != "") for (i = 1; i <= nsteps; i++) {
        id = order[i]; nc = split(created[id], cr, ",")
        for (q = 1; q <= nc; q++) { a = cr[q]; b = tok_at[j]
          if (overlap(a, b) || (length(b) > length(a) && substr(b, length(b) - length(a)) == "/" a)) prod = prod (prod == "" ? "" : ", ") id }
      }
      print name_at[j] "\t" usedby[key_at[j]] (prod == "" ? "" : "\tproduced by " prod)
    }
    exit 0
  }

  # --- header and plan-level -------------------------------------------------------------
  if (!("status" in hdr)) bad("header has no \"- status: draft\" (or approved)")
  else if (hdr["status"] != "draft" && hdr["status"] != "approved") bad("header status is \"" hdr["status"] "\"; it must be draft or approved")
  if (hdr["format"] != "2") bad("header has no \"- format: 2\"")
  if (!("folder" in hdr) || hdr["folder"] == "") bad("header has no \"- folder: <absolute project root>\"; a worker in another session cannot find the files without it")
  if (!nocontract && (!("definition" in hdr) || hdr["definition"] == "")) bad("header has no \"- definition: <contract path>\"")
  ns = split(SECTIONS, secs, "|")
  for (i = 1; i <= ns; i++) if (!(secs[i] in seen)) bad("missing section \"## " secs[i] "\"")
  split("Goal|Current state|Baseline", must, "|")
  for (i = 1; i <= 3; i++) if ((must[i] in seen) && content[must[i]] < 1) bad("section \"## " must[i] "\" is empty")
  if (n_assume < 1) bad("\"## Assumptions\" has no row (| A1 | assumption | verify by | cost | open |)")
  if (n_pre < 5)    bad("\"## Pre-mortem\" has " n_pre + 0 " lines; it needs at least 5 ways this plan could have failed")

  # --- step-level -----------------------------------------------------------------------
  for (i = 1; i <= nsteps; i++) {
    id = order[i]; parent = ispar[id]
    want = parent ? PARENT : LEAF
    nw = split(want, wf, "|")
    for (j = 1; j <= nw; j++) {
      f = wf[j]
      if (!((id, f) in seenf)) bad("step " id " (" title[id] "): missing \"" f "\"")
      else if (val[id, f] == "") bad("step " id ": \"" f "\" is empty")
      else if (val[id, f] ~ /^(TODO|TBD|todo|tbd|…|\.\.\.|[Ll]orem ipsum.*)\.?$/) bad("step " id ": \"" f "\" is a placeholder")
    }
    if (!parent && ((id, "Size") in val)) {
      sz = val[id, "Size"]; sub(/[ \t(,;].*/, "", sz)
      if (sz == "L") bad("step " id ": Size L is too big for a leaf; split it")
      else if (sz != "S" && sz != "M") bad("step " id ": Size must be S or M, not \"" val[id, "Size"] "\"")
    }
    if (!parent && ((id, "Complexity") in val) && ((id, "Model") in val)) {
      cx = tolower(val[id, "Complexity"]); md = tolower(val[id, "Model"])
      cl = (cx ~ /^low/) ? "low" : (cx ~ /^medium/) ? "medium" : (cx ~ /^high/) ? "high" : (cx ~ /^extreme/) ? "extreme" : ""
      ml = md; sub(/ .*/, "", ml); if (!(ml in mfam)) ml = ""
      if (cl == "") bad("step " id ": Complexity must start with low, medium, high or extreme")
      if (ml == "") bad("step " id ": Model must start with " mname[1] ", " mname[2] " or " mname[3])
      # The cheapest model that can pass the step'"'"'s check; escalate only for a stated reason.
      if (cl != "" && ml != "" && !((cl == "low" && ml == "sonnet") || (cl == "medium" && ml != "fable") || (cl == "high" && ml != "sonnet") || (cl == "extreme" && ml == "fable")))
        bad("step " id ": " ml " does not fit " cl " complexity (low: sonnet; medium: sonnet or opus; high: opus or fable; extreme: fable)")
      if (index(cx, " — ") == 0 && index(cx, " - ") == 0) bad("step " id ": Complexity gives no reason (low — <why>)")
      if (index(md, " — ") == 0 && index(md, " - ") == 0) bad("step " id ": Model gives no reason (" mname[1] " — <why>)")
    }
    if (((id, "For the AI") in val) && !parent && words(val[id, "For the AI"]) < 15)
      bad("step " id ": \"For the AI\" is under 15 words; a fresh agent could not carry it out")
    if (!parent) for (j = 1; j <= nw; j++) if (val[id, wf[j]] ~ /git commit (-a|--all)/)
      bad("step " id ": \"" wf[j] "\" uses `git commit -a`, which also commits other agents'"'"' half-done files; commit only this step'"'"'s paths (`git commit -m ... -- <paths>`)")

    if ((id, "Check") in val) {
      c = val[id, "Check"]; lc = tolower(c)
      e = index(lc, "expect"); t = index(lc, "today:")
      if (e == 0) bad("step " id ": Check names no expected result (write: `cmd` -> expect <result>)")
      if (!parent && t == 0) bad("step " id ": Check says nothing about what it shows today (write: today: <result>, or today: n/a, new)")
      if (index(c, "`") == 0 && index(lc, "look:") == 0 && index(lc, "http") == 0) bad("step " id ": Check is neither a command in backticks, a URL, nor a \"look:\"")
      cmd = tick(c); split(cmd, cw, /[ \t]+/)
      if (cmd != "" && (cw[1] == "true" || cw[1] == ":" || cw[1] == "echo" || cw[1] == "printf" || cmd == "exit 0"))
        bad("step " id ": Check runs `" cmd "`, which succeeds whatever the step did")
      if (!parent && e > 0 && t > e) {
        x = trim(substr(c, e + 6, t - e - 6)); sub(/[;,. ]+$/, "", x)
        y = trim(substr(c, t + 6)); sub(/[;,. ]+$/, "", y)
        if (y == "") bad("step " id ": Check has an empty \"today:\"; say what it shows now, or n/a, new")
        else if (tolower(x) == tolower(y)) bad("step " id ": Check expects what it shows today (" x "), so a pass proves nothing")
        # A check that expects a failure is false forever once the next step lands, so later
        # re-verification could never re-run it. It names the step after which it turns green.
        if (tolower(x) ~ /^(fail|an error|error|red)/) {
          if (!match(lc, /after [0-9]+(\.[0-9]+)*:/)) bad("step " id ": Check expects a failure, which stops being true once a later step lands; add \"after <id>: <result then>\" so it can be re-run")
          else { a = substr(lc, RSTART + 6, RLENGTH - 7); if (!(a in pos)) bad("step " id ": Check says \"after " a "\", which is not a step") }
        }
      }
    }
    for (j = 1; j <= nv; j++) {
      split("Check|Edge cases", vf, "|")
      # Words inside backticks are a command or a value (a test name, a grep pattern), not a claim.
      for (q = 1; q <= 2; q++) if ((id, vf[q]) in val) {
        s = val[id, vf[q]]; gsub(/`[^`]*`/, "", s)
        if (index(tolower(s), vague[j]) > 0) bad("step " id ": \"" vf[q] "\" says \"" vague[j] "\", which cannot fail; give a number, a value or a command")
      }
    }
    if ((id, "Edge cases") in val && !parent) {
      if (index(val[id, "Edge cases"], "→") == 0 && index(val[id, "Edge cases"], "->") == 0 && tolower(val[id, "Edge cases"]) !~ /^none/)
        bad("step " id ": Edge cases must be \"input -> result\" pairs, or \"none: <why>\"")
    }
    if ((id, "Door") in val) {
      d = val[id, "Door"]
      if (d !~ /^(two-way|one-way)/) bad("step " id ": Door must start with two-way or one-way")
      if (d ~ /^one-way/ && d !~ /approver: *[A-Za-z][A-Za-z]/) bad("step " id ": one-way door names no approver (one-way (approver: ...))")
    }
    if (((id, "Needs") in val) && !parent) {
      m = split(val[id, "Needs"], items, / · /)
      for (j = 1; j <= m; j++) {
        it = trim(items[j]); lit = tolower(it)
        if (lit == "none" || lit ~ /^none /) continue
        if (lit !~ /^(info|access|files|tools|environment|approvals|time): *[^ ]/) bad("step " id ": need \"" it "\" does not start with a kind (info, access, files, tools, environment, approvals, time)")
      }
    }
    if (((id, "Touches") in val) && !parent) {
      m = split(val[id, "Touches"], tt, / · /)
      for (j = 1; j <= m; j++) {
        if (tolower(tt[j]) !~ /\(write/) continue
        k = nticks(tt[j])
        if (k == 0) bad("step " id ": Touches \"" trim(tt[j]) "\" is written but names no path in backticks; the dispatcher cannot see it")
        else if (k > 2) bad("step " id ": Touches \"" trim(tt[j]) "\" holds more than one path; give each its own item, joined by \" · \"")
      }
    }
    if ((id, "Depends on") in val) {
      dv = val[id, "Depends on"]
      if (tolower(dv) !~ /^none/) {
        m = split(dv, ds, /[ ,;]+/)
        for (j = 1; j <= m; j++) {
          dd = ds[j]; if (dd == "") continue
          if (!(dd in pos))                     bad("step " id ": depends on " dd ", which does not exist")
          else if (index(id, dd ".") == 1)     bad("step " id ": depends on " dd ", its own parent; a parent finishes only when all its steps do, so this would wait forever")
          else if (pos[dd] >= pos[id])          bad("step " id ": depends on " dd ", which comes later; reorder (this also rules out cycles)")
        }
      }
    }
    if ((id, "Covers") in val) {
      m = split(val[id, "Covers"], cs, /[ ,;]+/)
      for (j = 1; j <= m; j++) {
        if (cs[j] ~ /^C[0-9]+-/ || (cs[j] ~ /^C[0-9]/ && index(cs[j], "–") > 0)) bad("step " id ": Covers \"" cs[j] "\": ranges are not read; list each criterion (C1, C2, C3)")
        if (cs[j] ~ /^C[0-9]+$/) { mentioned[cs[j]] = 1; if (parent) cov_par[cs[j]] = cov_par[cs[j]] " " id; else covered[cs[j]] = covered[cs[j]] " " id }
      }
    }
    # "If it fails: git checkout <file>" wipes every change to that file, including the work of other steps.
    if (!parent && match(val[id, "If it fails"], /git checkout +(-- +)?`?[^ `;,]+/)) {
      p = substr(val[id, "If it fails"], RSTART, RLENGTH); sub(/git checkout +(-- +)?`?/, "", p); sub(/^\.\//, "", p)
      for (j = 1; j <= nsteps; j++) { o = order[j]; if (o == id || ispar[o]) continue
        nx = split(wr[o], xa, ","); for (q = 1; q <= nx; q++) if (overlap(xa[q], p)) { bad("step " id ": \"If it fails\" runs `git checkout " p "`, which also wipes step " o "'"'"'s work on it; undo only this step'"'"'s own commit (`git revert <sha>`)"); q = nx; j = nsteps } }
    }
  }

  # Two leaves writing one path with no dependency between them run in an undefined order.
  for (i = 1; i <= nsteps; i++) {
    id = order[i]; if (ispar[id]) continue
    cl_ = ""; m = split(effdeps(id), ds, ",")
    for (j = 1; j <= m; j++) { d = ds[j]; if (!(d in pos)) continue
      if (!ispar[d]) cl_ = cl_ " " d " " closure[d]
      else for (q = 1; q <= nsteps; q++) if (index(order[q], d ".") == 1 && !ispar[order[q]]) cl_ = cl_ " " order[q] " " closure[order[q]] }
    closure[id] = cl_ " "
    for (j = 1; j < i; j++) { o = order[j]; if (ispar[o]) continue
      p = writes_overlap(id, o)
      if (p != "" && index(closure[id], " " o " ") == 0) warn("steps " o " and " id " both write `" p "` with no dependency between them, so their order is undefined: add one, or say in both why either order works")
    }
  }

  # --- against the definition of done ---------------------------------------------------
  if (contract == "" && !nocontract && hdr["definition"] != "" && hdr["definition"] != "none") {
    contract = hdr["definition"]; sub(/^~/, home, contract)
    if (contract !~ /^\//) contract = plandir "/" contract
  }
  if (contract == "" && !nocontract) bad("no definition given: pass the contract path, write \"- definition: <path>\" in the header, or pass --no-contract")
  else if (contract != "") {
    if ((getline ln < contract) < 0) bad("definition " contract " not found")
    else {
      close(contract)
      while ((getline ln < contract) > 0) {
        sub(/\r$/, "", ln)
        if (match(ln, /^- \[[ x-]\] C[0-9]+[ :·]/)) { cid = substr(ln, RSTART + 6, RLENGTH - 7); crit[cid] = 1; ncrit++ }
      }
      close(contract)
      if (ncrit == 0) bad("no criteria (- [ ] C1 ...) found in " contract)
      for (cid in crit) {
        if (cid in covered) continue
        if (cid in cov_par) bad("criterion " cid " is covered only by parent step" cov_par[cid] ", which does no work itself; name the leaf that moves it")
        else bad("criterion " cid " is covered by no step")
      }
      for (cid in mentioned) if (!(cid in crit)) bad("a step covers " cid ", which the definition does not have")
      for (cid in crit) if (index(cov_text " ", cid " ") == 0 && index(cov_text " ", cid "|") == 0) bad("\"## Coverage\" does not list " cid)
    }
  }

  # Pre-mortem lines must point at real steps.
  for (i = 1; i <= n_pre; i++) {
    t = pm_line[i]; if (match(tolower(t), /step: *[0-9]+(\.[0-9]+)*/)) { s = substr(tolower(t), RSTART, RLENGTH); sub(/step: */, "", s); if (!(s in pos)) bad("pre-mortem points at step " s ", which does not exist") }
  }

  if (n_bad > 0) { print n_bad " defect(s)"; exit 1 }
  print "plan ok: " nsteps " steps" (n_warn > 0 ? ", " n_warn " warning(s)" : "")
}
' "$plan"
