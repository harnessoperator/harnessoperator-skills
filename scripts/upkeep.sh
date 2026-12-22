#!/usr/bin/env bash
# harnessoperator-skills — upkeep: the checks and the reversible clean-up behind /upkeep.
# A finished project decays without anyone touching it: the README names files that moved,
# the site quotes last month's numbers, a certificate runs out, merged branches pile up,
# and 40 commits sit on one laptop. Nothing announces any of it. This script looks for
# each one and prints a finding with its fix, in the shape doctor.sh uses:
#
#   FAIL <id>  <what is wrong>     wrong or at risk now: a false public fact, work with no copy
#   WARN <id>  <what is wrong>     ageing: deal with it in this round or put it on the roadmap
#   SKIP <id>  <what and why>      not checked. Said out loud, or it would read as a pass
#     fix (ask):  ...              only after the user's yes
#     fix (manual): ...            needs judgement, or only the user can do it
#
# Usage: upkeep.sh check [--online] [dir]   all findings; read-only
#        upkeep.sh profile [dir]            print the profile's path; writes a starter if none
#        upkeep.sh due [dir]                one line when the project's check is overdue
#        upkeep.sh all [--online] [folder]  every project with a profile; with a folder, also
#                                           the git repos in it that have none
#        upkeep.sh tidy branches [dir]      archive local branches proven merged (refs/archive/)
#        upkeep.sh tidy worktree <path>...  remove finished worktrees
#        upkeep.sh tidy prune [dir]         forget worktrees whose folder is gone, keeping their commits
#        upkeep.sh archive <path>...        move untracked files out of the project
#        upkeep.sh restore <archive>        put one archive back: its folder, or its stamp
#        upkeep.sh channel <id> [version]   stamp a channel as reviewed today (and announced)
#
# State is in ~/.claude/upkeep/<project-slug>/, never in the repo: profile.json holds
# commands that this script runs, and a command that came with a cloned repo must not run.
# Without --online nothing leaves the machine. With it, requests go only to the project's
# own sites, GitHub, its package registry, endoflife.date and rdap.org.
# Needs bash, git and jq; gh, npm, composer, curl and openssl are used when present.
# Tests: bash tests/test-upkeep.sh, and tests/test-upkeep-safety.sh for what must never be lost

umask 077   # archived files and profiles can hold private things: owner-only
base="$HOME/.claude/upkeep"
self="bash ~/.claude/hooks/harnessoperator/upkeep.sh"
here=$(cd "$(dirname "$0")" && pwd)
die() { echo "upkeep: $*" >&2; exit 1; }
command -v jq >/dev/null || die "jq is required"

slug()  { printf '%s' "$1" | sed 's#[^A-Za-z0-9]#-#g'; }
# q: a value for a command the user may paste. Branch names and paths can hold spaces, quotes
# and $(...), and a branch name can come from a stranger's pull request.
q()     { printf '%q' "$1"; }
there() { [ -e "$1" ] || [ -L "$1" ]; }   # -e alone says no to a link whose target is gone
mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1"; }
size()  { stat -c %s "$1" 2>/dev/null || stat -f %z "$1"; }
# days <YYYY-MM-DD>: whole days since that date (negative: in the future). jq, because BSD
# and GNU date parse dates with different flags.
days()  { jq -n --arg d "${1:0:10}" 'try ((now - ($d + "T00:00:00Z" | fromdateiso8601)) / 86400 | floor) catch empty'; }
prof()  { [ -f "$pf" ] && jq -r "$@" "$pf"; }

# locate <dir>: sets root (the MAIN checkout, so every worktree shares one profile), dir_
# (the checkout asked about), state and pf.
locate() {
  dir_=$(cd "${1:-.}" 2>/dev/null && pwd -P) || die "no such folder: $1"
  isgit=; root=$dir_; common=; rem=
  if t=$(git -C "$dir_" rev-parse --show-toplevel 2>/dev/null); then
    isgit=1; dir_=$t; root=$t
    c=$(git -C "$t" rev-parse --git-common-dir); case "$c" in (/*) ;; (*) c="$t/$c" ;; esac
    common=$(cd "$c" && pwd -P); [ "${common##*/}" = .git ] && root=${common%/.git}
    rem=$(git -C "$root" remote | grep -x origin || git -C "$root" remote | head -1)
  fi
  state="$base/$(slug "$root")"
  # my-app and my/app make the same slug. The second one gets a folder of its own, or it would
  # run the first one's commands.
  c="$state-$(printf '%s' "$root" | cksum | cut -d' ' -f1)"
  if [ -d "$c" ]; then state=$c
  elif [ -f "$state/profile.json" ]; then
    t=$(jq -r '.path // empty' "$state/profile.json" 2>/dev/null); [ -z "$t" ] || [ "$t" = "$root" ] || state=$c
  fi
  pf="$state/profile.json"; [ -f "$pf" ] || return 0
  jq empty "$pf" 2>/dev/null || die "$pf is not valid JSON; fix it first"
  # A list written as one string would be read as empty, and its checks would vanish unsaid.
  t=$(jq -r 'def list(f): . == null or (type == "array" and all(.[]; f));
    [ if .facts    | list(type == "object" and (.id | type) == "string" and (.places | list(type == "object"))) then empty else "facts" end,
      if .sites    | list(type == "string" and test("^https?://[A-Za-z0-9][^\\s]*$")) then empty else "sites" end,
      if .runtimes | list(type == "object" and ((.product | strings | test("^[a-z0-9.-]+$")) // false) and (.cycle | type == "string" or type == "number")) then empty else "runtimes" end,
      if .channels | list(type == "object" and (.id | type) == "string") then empty else "channels" end,
      if .keep     | list(type == "string") then empty else "keep" end,
      if .every_days | . == null or type == "number" then empty else "every_days" end ] | join(", ")' "$pf" 2>&1)
  [ -z "$t" ] || die "in $pf the shape of these is wrong: $t. The example in /upkeep setup shows it"
}
# The branch work is merged into: the remote's default when there is one, since a local main
# can lag behind it for weeks. Nothing when it cannot be known: the branch that happens to be
# checked out is no substitute, everything it contains would count as merged.
default_branch() {
  local b
  [ -n "$rem" ] && git -C "$root" symbolic-ref -q --short "refs/remotes/$rem/HEAD" && return
  for b in ${rem:+"$rem/main" "$rem/master"}; do git -C "$root" show-ref -q --verify "refs/remotes/$b" && { echo "$b"; return; }; done
  for b in main master; do git -C "$root" show-ref -q --verify "refs/heads/$b" && { echo "$b"; return; }; done
  b=$(git -C "$root" for-each-ref refs/heads --format='%(refname)'); [ "$(count "$b")" = 1 ] && echo "${b#refs/heads/}"
}
# gh_repo: owner/name. The second pattern is an SSH alias (git@github-work:owner/name), used by
# people with two accounts; a host with other dots in it is a GitHub of somebody's own.
gh_repo() {
  [ -n "$rem" ] && git -C "$root" remote get-url "$rem" 2>/dev/null | sed -E 's#/+$##; s#\.git$##' |
    sed -nE -e 's#^(.*[/@])?github\.com(:[0-9]+)?[:/]([^/:]+/[^/:]+)$#\3#p' -e t \
      -e 's#^([^/@]+@)?(github\.com[^/:.]*|[^/:.@]*github[^/:.@]*):([^/:]+/[^/:]+)$#\3#p'
}
# kept <name or path>: on the profile's keep list, by the whole of it or by its last part.
kept()    { [ -f "$pf" ] && jq -e --arg x "$1" --arg b "${1##*/}" '(.keep // []) | index($x) // index($b)' "$pf" >/dev/null; }

# merged_prs: "<base branch> <last commit>" for every merged pull request, asked once per run and
# kept in $prs. A squash merge leaves no trace in git itself, so this is the only proof.
# shortcut: the newest 500. Work merged before those counts as unsaved, never the reverse.
merged_prs() {
  command -v gh >/dev/null && [ -n "$(gh_repo)" ] &&
    gh pr list -R "$(gh_repo)" --state merged --limit 500 --json baseRefName,headRefOid --jq '.[] | "\(.baseRefName) \(.headRefOid)"' 2>/dev/null
}
# is_merged <sha> <default>: the work is provably in the default branch: an ancestor of it, or
# exactly the last commit of a pull request merged into it. One merged into another branch may
# never have arrived.
is_merged() {
  [ -n "$2" ] || return 1
  git -C "$root" merge-base --is-ancestor "$1" "$2" 2>/dev/null || grep -qxF -- "${2#"$rem"/} $1" <<<"$prs"
}
# quiet <file>: git last wrote it more than three days ago. Another session may be about to
# commit on what is younger.
quiet() { [ $(( ($(date +%s) - $(mtime "$1" 2>/dev/null || echo 0)) / 86400 )) -ge "${HO_UPKEEP_QUIET:-3}" ]; }
# merged_branches: "<name> <sha>" of local branches that can go. One checked out anywhere is in
# use, whatever its history; and some names are a branch's job, not a piece of work.
standing='^(main|master|trunk|develop|dev|staging|production|gh-pages|release(/.*)?)$'
merged_branches() {
  local def sha ref wt name; def=$(default_branch)
  git -C "$root" for-each-ref refs/heads --format='%(objectname) %(refname) %(worktreepath)' |
  while read -r sha ref wt; do
    name=${ref#refs/heads/}
    [ -z "$wt" ] && [ "$name" != "${def#"$rem"/}" ] && ! grep -qE "$standing" <<<"$name" &&
      is_merged "$sha" "$def" && quiet "$common/logs/$ref" && ! kept "$name" && echo "$name $sha"
  done
}
# unsaved: "<name> (<commits>)" for every branch, and every worktree that is on no branch, with
# commits that are on no remote. The last commit of a merged pull request is on GitHub.
unsaved() {
  local sha ref n
  { git -C "$root" for-each-ref refs/heads --format='%(objectname) %(refname)'
    git -C "$root" worktree list --porcelain | awk '/^worktree /{w = substr($0, 10)} /^HEAD /{h = $2} /^detached$/{print h, "the worktree " w}'
  } | while read -r sha ref; do
    grep -q -- " $sha\$" <<<"$prs" && continue
    n=$(git -C "$root" rev-list --count "$sha" --not --remotes 2>/dev/null) || n="unreadable"
    [ "$n" = 0 ] || echo "${ref#refs/heads/} ($n)"
  done
}
# archive_ref <name> <sha>: names the commit under refs/archive/ and prints that name. An
# archived ref is not listed by git branch, not pushed, and keeps every commit; without one, git
# throws them away two weeks later. The sha is part of the name, so a second branch called
# "fix" cannot take the place of the first.
archive_ref() {
  local r; r="refs/archive/$(date +%F)/$1-${2:0:7}"
  git -C "$root" update-ref "$r" "$2" "" 2>/dev/null || [ "$(git -C "$root" rev-parse -q --verify "$r")" = "$2" ] || return 1
  echo "$r"
}
# worktree_state <path>: "free", or why the worktree must stay. git refuses to remove one with
# changes, but deletes IGNORED files without a word, and a .env or a local database may live
# nowhere else. So an ignored file keeps the worktree unless a tool recreates it (and never a
# folder named dist, build or vendor: those also hold releases and patched copies) or the main
# checkout has the very same.
# shortcut: a commit that was amended or reset away, and is only in this worktree's own reflog,
# goes with it, as git itself drops such commits after a month or so.
regenerated='(^|/)(node_modules|\.next|\.turbo|\.cache|__pycache__|\.venv|\.pytest_cache|coverage)/?$|(^|/)\.DS_Store$|\.pyc$'
worktree_state() {
  local w=$1 head g f st ign def
  def=$(default_branch)
  kept "$w" || kept "$(git -C "$w" branch --show-current 2>/dev/null)" && { echo "on the keep list"; return; }
  [ "$w" = "$(cat "$HOME/.claude/hooks/harnessoperator/source" 2>/dev/null)" ] && { echo "harnessoperator-skills is installed from it"; return; }
  git -C "$root" worktree list --porcelain | awk -v w="$w" '/^worktree /{on = (substr($0, 10) == w)} on && /^locked/{f=1} END{exit !f}' &&
    { echo "locked"; return; }
  head=$(git -C "$w" rev-parse HEAD 2>/dev/null) || { echo "unreadable"; return; }
  is_merged "$head" "$def" || { echo "has commits that are not in ${def:-a known default branch}"; return; }
  g=$(git -C "$w" rev-parse --absolute-git-dir)
  for f in rebase-merge rebase-apply MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD BISECT_LOG; do [ -e "$g/$f" ] && { echo "in the middle of a merge, rebase or bisect"; return; }; done
  f="$g/logs/HEAD"; [ -f "$f" ] || f="$g/HEAD"; quiet "$f" || { echo "used in the last ${HO_UPKEEP_QUIET:-3} days"; return; }
  # The user's git settings can hide untracked files and submodule changes: asked for by name.
  st=$(git -C "$w" status --porcelain -z --ignored --untracked-files=normal --ignore-submodules=none 2>/dev/null | tr '\0' '\n'; exit "${PIPESTATUS[0]}") || { echo "unreadable"; return; }
  grep -qv '^!! ' <<<"${st:-!! }" && { echo "has uncommitted or untracked files"; return; }
  git -C "$w" ls-files -v | grep -q '^[a-zS]' && { echo "has files whose changes git was told not to report"; return; }
  ign=$(sed -n 's/^!! //p' <<<"$st" | while IFS= read -r f; do
    [ -n "$f" ] || continue
    if grep -qE "$regenerated" <<<"$f"; then [ -n "$(find "$w/$f" -maxdepth 4 -name .git 2>/dev/null | head -1)" ] || continue
    else diff -rq "$w/$f" "$root/$f" >/dev/null 2>&1 && continue; fi
    printf '%s\n' "$f"; done | few 3)
  [ -n "$ign" ] && { echo "holds ignored files that exist nowhere else: $ign"; return; }
  echo free
}

# --- findings -----------------------------------------------------------------------------
# Each area prints its findings; the counts are read from that output. So the areas can run at
# the same time in subshells, and a slow registry does not hold up a slow website.
emit() { printf '%s %-24s %s\n' "$1" "$2" "$3"; [ -n "$4" ] && printf '  fix (%s): %s\n' "$4" "$5"; return 0; }
fail() { emit FAIL "$@"; }
warn() { emit WARN "$@"; }
skip() { emit SKIP "$@"; }
ok()   { echo OK; }
few()  { head -"${1:-5}" | paste -sd ',' - | sed 's/, */, /g'; }
count(){ printf '%s' "$1" | grep -c .; }
num()  { [ "$1" = 1 ] && echo "1 $2" || echo "$1 ${3:-$2s}"; }   # num 2 branch branches

check_risk() {   # work that exists in one place only
  local n r o w
  [ -n "$isgit" ] || { skip risk:git "not a git repo: history, branches and unpushed work cannot be checked"; return; }
  if [ -z "$rem" ]; then fail risk:remote "no remote: all $(git -C "$root" rev-list --count --branches) commits exist only on this machine" ask "create a private remote and push"
  else
    o=$(unsaved); r=""
    # A squash-merged branch has commits on no remote although its work is safe.
    if [ -z "$online" ]; then [ -n "$(gh_repo)" ] && r=". Squash-merged ones are counted too: --online tells them apart"
    elif [ -n "$prs_failed" ]; then r=". GitHub did not say which are merged, so squash-merged ones are counted too"; fi
    [ -n "$o" ] && fail risk:unpushed "commits that are on no remote, in $(num "$(count "$o")" place): $(few 6 <<<"$o")$r" ask "push each, or say it is abandoned" || ok
  fi
  o=$(git -C "$root" worktree list --porcelain | sed -n 's/^worktree //p' | while IFS= read -r w; do
    n=$(git -C "$w" status --porcelain --untracked-files=normal 2>/dev/null | wc -l | tr -d ' '); [ "$n" -gt 0 ] && echo "$(basename "$w") ($n)"; done)
  [ -n "$o" ] && warn risk:uncommitted "files changed or added and not committed, in $(num "$(count "$o")" checkout): $(few 6 <<<"$o")" manual "commit and push what matters; it exists only here" || ok
  n=$(git -C "$root" stash list --format='%ct' 2>/dev/null | awk -v t="$(($(date +%s) - 30 * 86400))" '$1 < t' | wc -l | tr -d ' ')
  [ "$n" -gt 0 ] && warn risk:stash "$(num "$n" stash stashes) older than 30 days" manual "git stash show -p each: commit it on a branch, or drop it" || ok
}

# prunable: "<commit> <path>" of each worktree record whose folder is not there.
prunable() { git -C "$root" worktree list --porcelain | awk '/^worktree /{w = substr($0, 10)} /^HEAD /{h = $2} /^prunable/{print h, w}'; }

junk='(\.bak|\.orig|\.rej|\.tmp|\.log|~|\.swp|\.DS_Store)$|\.bak[-.]|(^|/)(npm-debug|yarn-error)\.log|(^|/)[^/]* copy( [0-9]+)?(\.[^/.]+)?$'
check_clean() {
  local m n l w s free held
  if [ -n "$isgit" ]; then
    if [ -z "$(default_branch)" ]; then skip clean:branches "the default branch is not known, so nothing can be called merged: git remote set-head ${rem:-origin} --auto"
    else
      m=$(merged_branches); n=$(count "$m")
      [ "$n" -gt 0 ] && warn clean:branches "$(num "$n" "local branch" "local branches") already merged into $(default_branch): $(cut -d' ' -f1 <<<"$m" | few 6)" ask "$self tidy branches" || ok
    fi
    m=$(prunable | cut -d' ' -f2-)
    [ -n "$m" ] && warn clean:prune "$(num "$(count "$m")" worktree) whose folder is gone: $(few 4 <<<"$m")" ask "on a disk that is not mounted now? Leave it. Gone for good: $self tidy prune" || ok
    # A kept worktree is not a problem, except when stray files are all that keeps it.
    free=""; held=""
    while IFS= read -r w; do
      [ -n "$w" ] && [ "$w" != "$root" ] && [ -d "$w" ] || continue
      s=$(worktree_state "$w")
      case "$s" in (free) free+="$(q "$w")"$'\n' ;; ("holds ignored"*) held+="$w (${s##*: })"$'\n' ;; esac
    done <<<"$(git -C "$root" worktree list --porcelain | sed -n 's/^worktree //p')"
    free=${free%$'\n'}; held=${held%$'\n'}
    [ -n "$free" ] && warn clean:worktrees "$(num "$(count "$free")" "finished worktree"): merged, quiet, holding nothing else" ask "$self tidy worktree $(paste -sd ' ' - <<<"$free")" || ok
    [ -n "$held" ] && warn clean:worktree-files "$(num "$(count "$held")" "finished worktree") with ignored files that exist nowhere else: $(few 4 <<<"$held")" manual "save or drop those files, then tidy the worktree" || ok
    # -z everywhere names are read: without it git writes a name with an accent as octal codes.
    l=$(git -C "$dir_" ls-files -z | tr '\0' '\n' | grep -E "$junk")
    [ -n "$l" ] && warn clean:tracked "$(num "$(count "$l")" "committed leftover file"): $(few 5 <<<"$l")" ask "git rm them on a branch; history keeps them" || ok
    l=$(git -C "$dir_" ls-files -o --exclude-standard -z | tr '\0' '\n')
  else
    l=$(cd "$dir_" && find . \( -name node_modules -o -name vendor -o -name .git \) -prune -o -type f -print | sed 's#^\./##')
  fi
  s=$(grep -E "$junk" <<<"$l" | grep -v '\.DS_Store$' | while IFS= read -r f; do kept "$f" || printf '%s\n' "$f"; done)
  [ -n "$s" ] && warn clean:files "$(num "$(count "$s")" "leftover file"): $(few 5 <<<"$s")" ask "cd $(q "$dir_") && $self archive <paths>" || ok
  # Outside git every large file would be listed, wanted or not; only git knows which are strays.
  [ -n "$isgit" ] || return 0
  s=$(head -5000 <<<"$l" | while IFS= read -r f; do n=$(size "$dir_/$f" 2>/dev/null); [ "${n:-0}" -gt 10485760 ] && ! kept "$f" && echo "$f ($((n / 1048576)) MB)"; done)
  [ -n "$s" ] && warn clean:big "large files, neither committed nor ignored: $(few 5 <<<"$s")" ask "ignore, commit or archive each" || ok
}

check_docs() {
  local f p miss gone have l n tag d un def up
  cd "$dir_" || return; def=$(default_branch); def=${def:-HEAD}
  [ -f "$dir_/README.md" ] || [ -f "$dir_/README" ] || warn docs:readme "no README" manual "write one: what it is, who for, how to run it"
  # A path named in the docs is stale when the repo once had it and no longer does. "Never had
  # it" is usually an example or a path on a server, so it proves nothing and is not reported.
  gone=""; have=""
  if [ -n "$isgit" ]; then
    gone=$(git -C "$dir_" log --no-renames --diff-filter=D --name-only --format= -z 2>/dev/null | tr '\0' '\n' | sort -u); have=$(git -C "$dir_" ls-files -z | tr '\0' '\n' | sed 's#^#/#')
  fi
  miss=""; l=""
  for f in README.md CLAUDE.md AGENTS.md CONTRIBUTING.md docs/*.md; do
    [ -f "$dir_/$f" ] || continue
    # A link that climbs out of the repo is an address on GitHub (../../issues), not a file.
    up=../; [ "$(dirname "$f")" = . ] || up=../../
    if [ -n "$gone" ]; then
      while IFS= read -r p; do
        [ -n "$p" ] && [ ! -e "$dir_/$p" ] && [ ! -e "$dir_/$(dirname "$f")/$p" ] && grep -qxF -- "$p" <<<"$gone" &&
          ! awk -v p="/$p" 'length($0) >= length(p) && substr($0, length($0) - length(p) + 1) == p { f = 1; exit } END { exit !f }' <<<"$have" && miss+="$f names $p"$'\n'
      done <<<"$(grep -oE '`[A-Za-z0-9_.@-]+(/[A-Za-z0-9_.@-]+)*\.[A-Za-z0-9]{1,6}`' "$dir_/$f" | tr -d '`' | sort -u)"
    fi
    while IFS= read -r p; do
      p=${p%%#*}; p=${p%%\?*}; p=${p%% *}; p=${p//%20/ }
      case "$p" in (""|*:*|/*|\<*|*\{*|*\**|"$up"*) continue ;; esac
      [ -e "$dir_/$(dirname "$f")/$p" ] || l+="$f links to $p"$'\n'
    done <<<"$(awk '/^ *```/{c = !c; next} !c' "$dir_/$f" | sed 's/`[^`]*`//g' | grep -oE '\]\(([^()]|\([^()]*\))+\)' | sed 's/^](//; s/)$//' | sort -u)"
  done
  [ -n "$miss" ] && fail docs:paths "$(num "$(count "$miss")" mention) in the docs of a file since deleted or moved: $(few 5 <<<"${miss%$'\n'}")" manual "point each to where it went, or cut the sentence" || ok
  [ -n "$l" ] && fail docs:links "$(num "$(count "$l")" link) in the docs to nowhere: $(few 5 <<<"${l%$'\n'}")" manual "fix or remove each" || ok
  [ -n "$isgit" ] || return 0
  tag=$(git -C "$root" describe --tags --abbrev=0 --match 'v[0-9]*' --match '[0-9]*.[0-9]*' "$def" 2>/dev/null) || return 0
  d=$(( ($(date +%s) - $(git -C "$root" log -1 --format=%ct "$tag")) / 86400 ))
  n=$(git -C "$root" rev-list --count "$tag..$def")
  if [ "$n" -gt 0 ] && [ "$d" -gt 30 ]; then warn docs:release "$(num "$n" commit) since $tag, $d days ago: whoever installs the release does not have that work" ask "cut a release, or note why not"; else ok; fi
  if [ -f "$dir_/CHANGELOG.md" ]; then
    un=$(awk '/^## /{on = (tolower($0) ~ /unreleased/)} on && /^[-*] /{n++} END{print n + 0}' "$dir_/CHANGELOG.md")
    [ "$n" -gt 5 ] && [ "$un" -eq 0 ] && warn docs:changelog "$n commits since $tag and nothing under Unreleased in CHANGELOG.md" manual "write what changed for the user" || ok
  else warn docs:changelog "releases are tagged but there is no CHANGELOG.md" manual "start one with the next release"; fi
}

check_tech() {
  local j a b p c f e t
  if [ -f "$dir_/package.json" ] && jq -e '(.dependencies // {}) + (.devDependencies // {}) | length > 0' "$dir_/package.json" >/dev/null 2>&1; then
    a=""; for f in package-lock.json bun.lock bun.lockb pnpm-lock.yaml yarn.lock; do [ -f "$dir_/$f" ] && a=$f && break; done
    [ -n "$a" ] || fail tech:lockfile "package.json has dependencies but no lockfile: every install can differ" ask "install once and commit the lockfile"
    if [ -z "$online" ]; then skip tech:npm "dependency versions and advisories need --online"
    elif [ "$a" != package-lock.json ] || ! command -v npm >/dev/null; then skip tech:npm "not an npm lockfile (${a:-none}), or npm is missing: run its own audit and outdated by hand"
    else
      (cd "$dir_" && npm outdated --json > "$tmp/outdated" 2>/dev/null; echo $? > "$tmp/outdated.rc") &
      j=$(cd "$dir_" && npm audit --json 2>/dev/null); wait
      # Both exit 1 when they find something AND when they fail, so the answer's shape decides.
      a=$(jq -r '.metadata.vulnerabilities | objects | "\(.critical + .high) \(.moderate + .low)"' <<<"$j" 2>/dev/null)
      if [ -z "$a" ]; then skip tech:audit "npm audit did not answer"
      elif [ "${a% *}" -gt 0 ]; then fail tech:audit "${a% *} high or critical advisories (${a#* } lower): $(jq -r '[.vulnerabilities[] | select(.severity == "high" or .severity == "critical") | .name] | .[:5] | join(", ")' <<<"$j")" ask "update those first, alone, with the tests before and after"
      elif [ "${a#* }" -gt 0 ]; then warn tech:audit "${a#* } moderate or low advisories" ask "update with the next batch"; else ok; fi
      j=$(cat "$tmp/outdated"); [ -n "$j" ] || [ "$(cat "$tmp/outdated.rc")" != 0 ] || j="{}"
      if ! jq -e 'type == "object" and ([.error | objects | select(has("code") or has("summary"))] == [])' <<<"$j" >/dev/null 2>&1; then skip tech:outdated "npm outdated did not answer"
      else
        a=$(jq -r 'to_entries | map(.value |= (if type == "array" then .[0] else . end)) | map(select((.value.wanted // "") != "" and (.value.wanted | split(".")[0]) != (.value.latest | split(".")[0])) | .key) | "\(length) \(.[:5] | join(", "))"' <<<"$j" 2>/dev/null)
        b=$(jq -r 'length' <<<"$j")
        [ "$b" -gt 0 ] && warn tech:outdated "$(num "$b" package) behind, ${a%% *} by a major version: ${a#* }" ask "patch and minor together; each major alone" || ok
      fi
    fi
  fi
  if [ -f "$dir_/composer.lock" ]; then
    if [ -z "$online" ] || ! command -v composer >/dev/null; then skip tech:composer "needs --online and composer"
    else
      # --locked reads the lock file and runs none of the project's own code.
      j=$(cd "$dir_" && composer audit --locked --no-plugins --no-scripts --format=json 2>/dev/null)
      if ! jq -e 'has("advisories")' <<<"$j" >/dev/null 2>&1; then skip tech:composer-audit "composer audit did not answer"
      else
        a=$(jq -r '[.advisories | objects | to_entries[] | select(.value | length > 0) | .key] | join(", ")' <<<"$j")
        [ -n "$a" ] && fail tech:composer-audit "packages with advisories: $a" ask "update those first, alone, with the tests before and after" || ok
      fi
    fi
  fi
  for f in requirements.txt pyproject.toml Cargo.toml go.mod Gemfile; do
    [ -f "$dir_/$f" ] && skip "tech:$f" "no built-in check: run the ecosystem's own audit and outdated commands"
  done
  # Runtimes are named in the profile, so no parser guesses a version out of a Dockerfile.
  while IFS=$'\t' read -r p c f; do
    [ -n "$p" ] || continue
    if [ -n "$f" ] && ! grep -qF -- "$c" "$dir_/$f" 2>/dev/null; then
      warn "tech:runtime:$p" "the profile says $p $c, but $f does not mention $c" manual "correct runtimes in $pf"; continue; fi
    [ -n "$online" ] || { skip "tech:runtime:$p" "support dates need --online"; continue; }
    j=$(get "https://endoflife.date/api/v1/products/$p/releases/$c")
    e=$(jq -r '.result | objects | if .isEol then "past \(.eolFrom // "")" else (.eolFrom // "none") end' <<<"$j" 2>/dev/null)
    case "$e" in
      ("") skip "tech:runtime:$p" "endoflife.date has no $p $c" ;;
      (past*) fail "tech:runtime:$p" "$p $c is out of support since${e#past}: no more security fixes" ask "plan the upgrade: /roadmap add" ;;
      (none) ok ;;
      (*) t=$(days "$e"); [ -n "$t" ] && [ "$t" -gt -120 ] && warn "tech:runtime:$p" "$p $c loses support on $e, in $((-t)) days" ask "plan the upgrade: /roadmap add" || ok ;;
    esac
  done <<<"$(prof '.runtimes[]? | [.product, (.cycle | tostring), .file // ""] | @tsv')"
}

# fetch: curl for addresses that may come from a web page. -g and --proto: such an address may
# not expand into a range, or name a file on this machine. ua is generic on purpose: no project
# or user name leaves. Never put an address in -w: curl reads that as a format, and since 8.3 a
# format can write to any file.
fetch() { curl -gsL --proto '=http,https' --max-time 20 -A 'Mozilla/5.0 (upkeep check)' "$@" 2>/dev/null; }
get() { fetch -f "$1"; }   # the body, or nothing
# flat: one line of plain text, so a phrase that wraps or is split by a tag still matches.
flat() { LC_ALL=C tr '\n\t' '  ' | { [ -n "$1" ] && LC_ALL=C sed 's/<[^>]*>/ /g' || cat; } | LC_ALL=C tr -s ' '; }

# A fact is something true about the project that is written down in more than one place: how
# many commands it has, the price, the supported version. Each has one source (a command, or a
# value the user set), and every place that repeats it is compared with that source.
check_facts() {
  local id cmd truth kind where re text got n=0
  while IFS= read -r row; do
    [ -n "$row" ] || continue
    id=$(jq -r .id <<<"$row"); cmd=$(jq -r '.cmd // empty' <<<"$row")
    if [ -n "$cmd" ]; then truth=$(cd "$dir_" && bash -c "$cmd" 2>/dev/null | head -1 | sed 's/^ *//; s/ *$//')
    else truth=$(jq -r '.value // empty | tostring' <<<"$row"); fi
    [ -n "$truth" ] || { fail "fact:$id" "its source gives nothing: ${cmd:-no cmd or value}" manual "correct it in $pf"; continue; }
    while IFS=$'\t' read -r kind where re; do
      [ -n "$kind" ] || continue
      n=$((n + 1)); text=""
      case "$kind" in
        (file) [ -f "$dir_/$where" ] || { fail "fact:$id@$where" "the file is gone" manual "correct the place in $pf"; continue; }
          text=$(flat < "$dir_/$where") ;;
        (url) [ -n "$online" ] || { skip "fact:$id@$where" "needs --online"; continue; }
          text=$(get "$where" | flat html)
          [ -n "$text" ] || { fail "fact:$id@$where" "the page does not answer" manual "is it down or moved?"; continue; } ;;
        (github) [ -n "$online" ] || { skip "fact:$id@github" "needs --online"; continue; }
          text=$(jq -r --arg k "$where" '.[$k] // empty | tostring' <<<"$ghj")
          [ -n "$text" ] || { skip "fact:$id@github" "gh gave no $where"; continue; }
          where="github $where" ;;
      esac
      got=$(jq -rn --arg t "$text" --arg re "$re" 'try ([$t | match($re; "g") | (.captures[0].string // .string)] | unique | join(" and ")) catch "!bad pattern"')
      if [ "$got" = "!bad pattern" ]; then fail "fact:$id@$where" "not a regular expression: $re" manual "correct it in $pf"
      elif [ -z "$got" ]; then warn "fact:$id@$where" "nothing matches /$re/: the text changed, or JavaScript draws it" manual "look at the page, then correct the pattern in $pf"
      elif [ "$got" != "$truth" ]; then fail "fact:$id@$where" "says $got; the truth is $truth" ask "correct it there"
      else ok; fi
    done <<<"$(jq -r '.places[]? | (if .file then ["file", .file] elif .url then ["url", .url] else ["github", .github] end) + [.re] | join("\t")' <<<"$row")"
  done <<<"$(prof -c '.facts[]?')"
  [ "$n" -gt 0 ] || [ ! -f "$pf" ] || skip facts "the profile lists no facts: nothing compares the README, the site and GitHub with the project" manual "add facts to $pf"
}

# expiry <domain>: the date its registration runs out, or nothing. Some registries (.io) have no
# RDAP service, but answer whois, which can hang for a minute.
expiry() {
  local e n y
  e=$(get "https://rdap.org/domain/$1" | jq -r '[.events[]? | select(.eventAction == "expiration") | .eventDate][0] // empty' 2>/dev/null)
  if [ -z "$e" ] && command -v whois >/dev/null; then
    whois "$1" > "$tmp/whois" 2>/dev/null & n=$!; (sleep 15; kill $n) >/dev/null 2>&1 & y=$!
    wait $n; kill $y 2>/dev/null
    e=$(grep -iE '(expir[a-z]*|renewal)( date)?:|paid-till:' "$tmp/whois" | grep -oE '20[0-9]{2}[-.][0-9]{2}[-.][0-9]{2}' | head -1 | tr . -)
  fi
  echo "$e"
}

check_sites() {
  local u host hp h pages bad n s j e y page code
  while IFS= read -r u; do
    [ -n "$u" ] || continue
    host=$(sed -E 's#^https?://##; s#[/:].*##' <<<"$u"); s=$(sed -E 's#^(https?://[^/]+).*#\1#' <<<"$u"); hp=$(sed -E 's#^https?://(www\.)?##; s#/.*##' <<<"$u")
    [ -n "$online" ] || { skip "site:$host" "needs --online"; continue; }
    page="$tmp/page"; code=$(fetch -o "$page" -w '%{http_code}' "$u")
    if [ "$code" != 200 ]; then fail "site:$host" "$u answers ${code:-nothing}" manual "is it down, moved or retired?"; continue; fi; ok
    # A footer year is the first thing a visitor reads as "nobody is here any more".
    y=$(flat html < "$page" | grep -oE '(©|&copy;|[Cc]opyright)[^.<]{0,40}' | grep -oE '20[0-9]{2}' | sort -n | tail -1)
    [ -n "$y" ] && [ "$y" -lt "$(date +%Y)" ] && [ "$(date +%m)" != 01 ] && warn "site:year:$host" "the footer says $y" ask "correct it" || ok
    case "$u" in (https:*) if command -v openssl >/dev/null; then
      e=$(openssl s_client -connect "$host:443" -servername "$host" </dev/null 2>/dev/null)
      if ! openssl x509 -noout <<<"$e" 2>/dev/null; then skip "site:cert:$host" "could not read the certificate"
      elif ! openssl x509 -noout -checkend $((14 * 86400)) <<<"$e" >/dev/null 2>&1; then fail "site:cert:$host" "the certificate runs out within 14 days: $(openssl x509 -noout -enddate <<<"$e" | cut -d= -f2)" manual "its automatic renewal is not working: check the host"
      else ok; fi; fi ;; esac
    # The registry knows the registered name, not app.name: drop one label at a time, but never
    # down to a name that others register under (com.pl has an expiry date of its own).
    # shortcut: such names are told by their shape; a list of them all is 15,000 lines.
    h=${host#www.}; while :; do
      e=$(expiry "$h"); [ -z "$e" ] || break
      h=${h#*.}; case "$h" in (*.*) ;; (*) break ;; esac
      grep -qE '^(com?|net|org|edu|gov|mil|ac|or|ne|go|gob|info|biz|waw|ltd|plc|me)\.[a-z]{2}$' <<<"$h" && break; done
    if [ -z "$e" ]; then skip "site:domain:$host" "no registry gives an expiry date: look it up where the domain was bought"
    elif n=$(days "$e") && [ "$n" -gt -45 ]; then fail "site:domain:$host" "the domain $h runs out on ${e:0:10}, in $((-n)) days" manual "renew it, and turn on automatic renewal"; else ok; fi
    # Only pages of this site: a sitemap is text from the web, and must not choose whom we ask.
    # shortcut: a sitemap index (sitemaps of sitemaps) is not followed, and only the first 60
    # pages are asked. Raise the limit when a project needs it.
    pages=$(get "$s/sitemap.xml" | tr '\n\r\t' '   ' | grep -oE '<loc>[^<]+' | sed -E 's/<loc> *//; s/ *$//; s/&amp;/\&/g' | grep -E '^https?://[^[:space:][:cntrl:]]+$' | grep -v '\.xml$' |
      awk -v h="$hp" '{ u = $0; sub(/^https?:\/\/(www\.)?/, "", u); if (u == h || index(u, h "/") == 1) print }' | head -60)
    bad=$(printf '%s' "$pages" | tr '\n' '\0' | xargs -0 -P 8 -n 1 sh -c 'printf "%s %s\n" "$(curl -gsL --proto "=http,https" --max-time 20 -A "Mozilla/5.0 (upkeep check)" -o /dev/null -w "%{http_code}" "$1" 2>/dev/null)" "$1"' sh 2>/dev/null)
    if [ -z "$pages" ] || [ -z "$bad" ]; then skip "site:pages:$host" "no sitemap.xml that lists its pages, so only $u was asked"
    else
      bad=$(grep -v '^200 ' <<<"$bad")
      [ -n "$bad" ] && fail "site:pages:$host" "$(count "$bad") of $(count "$pages") sitemap pages do not answer 200: $(few 4 <<<"$bad")" manual "restore, redirect, or take them out of the sitemap" || ok
    fi
    j=$(get "$s/.well-known/security.txt" | sed -n 's/^[Ee]xpires: *//p' | tr -d '\r' | head -1)
    [ -n "$j" ] && n=$(days "$j") && [ -n "$n" ] && [ "$n" -gt -30 ] && fail "site:security.txt:$host" "Expires is ${j:0:10}; after it, finders treat the contact as dead" ask "set it under a year ahead"
  done <<<"$(prof '.sites[]?')"
}

check_github() {
  local r a n def
  [ -n "$rem" ] || return 0; def=$(default_branch)
  r=$(gh_repo); [ -n "$r" ] || { skip github "the remote is not on github.com: pull requests, issues and CI are not checked"; return; }
  [ -n "$online" ] || { skip github "pull requests, issues and alerts need --online"; return; }
  [ -n "$ghj" ] || { skip github "gh is missing, not signed in, or cannot see $r"; return; }
  # Each answer is tested: a request that failed gives the same empty list as a tidy project.
  if ! a=$(gh pr list -R "$r" --limit 100 --json number,title,createdAt --jq '.[] | select((now - (.createdAt | fromdateiso8601)) > 14*86400) | "#\(.number) \(.title[:50])"' 2>/dev/null); then skip github:prs "gh did not answer"
  elif [ -n "$a" ]; then warn github:prs "$(num "$(count "$a")" "pull request") open for over 14 days: $(few 4 <<<"$a")" ask "merge, finish or close each"; else ok; fi
  if ! a=$(gh issue list -R "$r" --limit 100 --json number,title,createdAt,comments --jq '.[] | select((.comments | length) == 0 and (now - (.createdAt | fromdateiso8601)) > 14*86400) | "#\(.number) \(.title[:50])"' 2>/dev/null); then skip github:issues "gh did not answer"
  elif [ -n "$a" ]; then warn github:issues "$(num "$(count "$a")" issue) with no answer for over 14 days: $(few 4 <<<"$a")" ask "answer, plan or close each"; else ok; fi
  # The newest finished run of each workflow on the default branch: the cross visitors see.
  if [ -z "$def" ] || ! a=$(gh run list -R "$r" --branch "${def#"$rem"/}" --limit 30 --json workflowName,conclusion,createdAt \
    --jq '[.[] | select(.conclusion != "" and .conclusion != "cancelled" and .conclusion != "skipped")] | group_by(.workflowName)[] | max_by(.createdAt) | select(.conclusion != "success" and .conclusion != "neutral") | "\(.workflowName) (\(.createdAt[:10]))"' 2>/dev/null); then skip github:ci "gh did not answer, or the default branch is not known"
  elif [ -n "$a" ]; then fail github:ci "the last run on the default branch failed: $(few 4 <<<"$a")" ask "fix it, or remove the workflow and what the docs say about it"; else ok; fi
  n=$(gh api "repos/$r/dependabot/alerts?state=open&per_page=100" --jq length 2>/dev/null)
  case "$n" in (0) ok ;; (""|*[!0-9]*) skip github:alerts "Dependabot alerts are off, or this account cannot read them" ;;
    (*) fail github:alerts "$n open Dependabot alerts" ask "fix, or dismiss each with a reason" ;; esac
  if [ "$(jq -r '.visibility // ""' <<<"$ghj")" = PUBLIC ]; then
    [ -n "$(cd "$dir_" && ls LICENSE* COPYING* 2>/dev/null)" ] && ok || warn github:license "public, with no licence: nobody may legally use it" manual "choose one"
    [ -n "$(cd "$dir_" && ls SECURITY.md .github/SECURITY.md docs/SECURITY.md 2>/dev/null)" ] && ok || warn github:security "public, with no SECURITY.md: a finder has nowhere to report" ask "add one with a contact"
    [ -n "$(jq -r '.description // ""' <<<"$ghj")" ] && ok || warn github:description "the repo has no description" ask "one sentence: what it is, for whom"
  fi
}

# Channels are places no script can read (X, LinkedIn, a store listing, a directory entry).
# What can be known is when somebody last looked, and which release was last told there.
check_channels() {
  local id every rev ann tag d
  tag=""; [ -n "$isgit" ] && tag=$(git -C "$root" describe --tags --abbrev=0 --match 'v[0-9]*' --match '[0-9]*.[0-9]*' "$(d=$(default_branch); echo "${d:-HEAD}")" 2>/dev/null)
  while IFS='|' read -r id every rev ann; do
    [ -n "$id" ] || continue
    d=$(days "$rev")
    if [ -z "$d" ]; then warn "channel:$id" "never reviewed" manual "compare its text with the README, then: $self channel $id"
    elif [ "$d" -gt "$every" ]; then warn "channel:$id" "last reviewed $d days ago (every $every)" manual "compare its text with the README, then: $self channel $id"
    else ok; fi
    # announced "never" is a channel that does not carry releases.
    [ -n "$tag" ] && [ "$ann" != never ] && [ "$ann" != "$tag" ] && warn "channel:$id:news" "$tag was not announced there (last: ${ann:-none})" manual "draft it, the user posts it, then: $self channel $id $tag"
  done <<<"$(prof '.channels[]? | [.id, (.every_days // 90 | tostring), .reviewed // "", .announced // ""] | join("|")')"
}

check_roadmap() {
  local line n=0
  [ -f "$here/roadmap.sh" ] || return 0
  while IFS= read -r line; do
    case "$line" in (FAIL*|WARN*) n=1; set -- "${line%% *}" "$(sed -E 's/^[A-Z]+ +([^ ]+) .*/\1/' <<<"$line")" "$(sed -E 's/^[A-Z]+ +[^ ]+ +//' <<<"$line")"
      if [ "$1" = FAIL ]; then fail "$2" "$3" manual "/roadmap"; else warn "$2" "$3" manual "/roadmap"; fi ;; esac
  done <<<"$(bash "$here/roadmap.sh" check "$dir_" 2>/dev/null)"
  [ "$n" = 1 ] || ok
}

last_check() { ls -t "$state"/checks/*.txt 2>/dev/null | head -1; }

cmd=${1:-}; [ $# -gt 0 ] && shift
case "$cmd" in
(check)
  online=; d=.
  for a in "$@"; do case "$a" in (--online) online=1 ;; (-*) die "unknown option $a" ;; (*) d=$a ;; esac; done
  locate "$d"
  status=$(prof '.status // "active"'); status=${status:-active}
  echo "upkeep: $root · $status · $([ -n "$online" ] && echo online || echo 'offline: sites, GitHub and registries not asked')"
  [ -f "$pf" ] || echo "No profile yet, so facts, sites, runtimes and channels are not checked. Write one: $self profile"
  ghj=""; [ -n "$online" ] && command -v gh >/dev/null && [ -n "$(gh_repo)" ] &&
    ghj=$(gh repo view "$(gh_repo)" --json description,homepageUrl,visibility,isArchived 2>/dev/null)
  tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
  prs=""; prs_failed=""; [ -n "$online" ] && [ -n "$(gh_repo)" ] && { prs=$(merged_prs) || prs_failed=1; }
  check_retired() {
    grep -qiE 'archived|no longer maintained|superseded|retired' <<<"$(head -20 "$dir_/README.md" 2>/dev/null)" && ok ||
      warn docs:retired "archived, but the top of the README does not say so" manual "one line: archived, since when, what to use instead"
    [ -n "$ghj" ] && [ "$(jq -r .isArchived <<<"$ghj")" = false ] && warn github:archive "archived, but the GitHub repo still takes issues" ask "gh repo archive $(gh_repo)" || ok
  }
  # The status decides how much care a project gets: a retired one should not be nagged about
  # its roadmap, and an active one should not be let off.
  case "$status" in
    (active)   areas="risk facts sites tech docs github channels roadmap clean" ;;
    (stable)   areas="risk facts sites tech docs github channels clean" ;;
    (paused)   areas="risk sites clean" ;;
    (archived) areas="risk retired" ;;
    (*) die "status is \"$status\" in $pf; use active, stable, paused or archived" ;;
  esac
  for a in $areas; do "check_$a" > "$tmp/$a.out" 2>/dev/null & done; wait
  found=$(for a in $areas; do cat "$tmp/$a.out"; done)
  grep -vx OK <<<"$found"
  tally() { grep -cE "^$1( |\$)" <<<"$found"; }
  fails=$(tally FAIL); warns=$(tally WARN); skips=$(tally SKIP); oks=$(tally OK)
  echo; echo "upkeep: $fails fail, $warns warn, $skips skipped, $oks ok"
  [ -f "$pf" ] || exit 0
  # Compared only with a check of the same kind and status: an offline run, or a paused
  # project, looks at less, and the rest would read as fixed.
  kind=$status.$([ -n "$online" ] && echo online || echo offline); mkdir -p "$state/checks"
  prev=$(ls -t "$state"/checks/*."$kind".txt 2>/dev/null | head -1)
  found=$(sed -nE 's/^(FAIL|WARN|SKIP) +([^ ]+) .*/\1 \2/p' <<<"$found")
  now_=$(grep -E '^(FAIL|WARN) ' <<<"$found" | cut -d' ' -f2 | sort -u)
  if [ -n "$prev" ]; then
    was=$(grep -E '^(FAIL|WARN) ' "$prev" | cut -d' ' -f2 | sort -u)
    # Something this run skipped is unknown, not fixed.
    skipped=$(sed -n 's/^SKIP //p' <<<"$found")
    gone=$(comm -23 <(echo "$was") <(echo "$now_") | grep -vxF -- "${skipped:-none}" | few 8)
    new=$(comm -13 <(echo "$was") <(echo "$now_") | few 8)
    p=$(basename "$prev"); echo "since ${p:0:10}: fixed: ${gone:-none} · new: ${new:-none}"
  fi
  { echo "# fail $fails warn $warns skip $skips ok $oks"; printf '%s\n' "$found"; } > "$state/checks/$(date +%Y-%m-%d_%H%M%S).$kind.txt"
  ls -t "$state"/checks/*.txt | tail -n +25 | tr '\n' '\0' | xargs -0 rm -f ;;

(profile)
  locate "$1"
  if [ ! -f "$pf" ]; then
    mkdir -p "$state"
    jq -n --arg p "$root" '{path: $p, status: "active", every_days: 30, facts: [], sites: [], runtimes: [], channels: [], keep: []}' > "$pf"
    echo "written: a starter with empty lists; fill it in" >&2
  fi
  echo "$pf" ;;

(due)
  # Called at every session start by hooks/checkpoint.sh, so: silent unless overdue, no network.
  locate "$1" 2>/dev/null; [ -f "$pf" ] || exit 0
  every=$(prof '.every_days // 30'); [ "$(prof '.status // "active"')" = archived ] && exit 0
  l=$(last_check)
  if [ -z "$l" ]; then echo "This project has an upkeep profile but was never checked: /upkeep."
  else n=$(( ($(date +%s) - $(mtime "$l")) / 86400 )); [ "$n" -gt "$every" ] && echo "Upkeep is due: last checked $n days ago (every $every). Offer /upkeep once, after the user's own request."; fi
  exit 0 ;;

(all)
  online=; [ "$1" = --online ] && { online=1; shift; }
  printf '%-34s %-9s %-11s %5s %5s  %s\n' project status checked fail warn note
  seen=""
  for f in "$base"/*/profile.json; do
    [ -f "$f" ] || continue
    root=$(jq -r '.path // empty' "$f" 2>/dev/null); state=${f%/profile.json}; pf=$f
    [ -n "$root" ] || { echo "unreadable: $f"; continue; }
    seen+="$root"$'\n'; l=$(last_check); s=$(prof '.status // "active"'); note=""; c=never; a=-; w=-
    if [ -n "$l" ]; then c=$(basename "$l"); c=${c:0:10}; read -r _ _ a _ w _ <<<"$(head -1 "$l")"; fi
    [ -d "$root" ] || note="folder is gone"
    [ -z "$note" ] && [ "$s" != archived ] && { [ -z "$l" ] || [ "$(days "$c")" -gt "$(prof '.every_days // 30')" ]; } && note=due
    printf '%-34s %-9s %-11s %5s %5s  %s\n' "$(basename "$root")" "$s" "$c" "$a" "$w" "$note"
  done
  [ -n "$1" ] || exit 0
  top=$(cd "$1" 2>/dev/null && pwd -P) || die "no such folder: $1"
  # Repos nobody has decided about yet: enough to choose a status, not a full check. A linked
  # worktree has a .git file, not a folder; it belongs to its main checkout.
  # Asked eight at a time: one after another, a folder of 200 repos takes minutes.
  tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT; i=0
  look() {
    locate "$1"; t=$(git -C "$root" log -1 --all --format=%ct 2>/dev/null); [ -n "$t" ] || return
    prs=""; [ -n "$online" ] && prs=$(merged_prs)
    if [ -z "$rem" ]; then n="no remote"; else n=$(count "$(unsaved)"); fi
    printf '%-34s %11sd %9s %8s\n' "$(basename "$root")" "$(( ($(date +%s) - t) / 86400 ))" "$n" "$(git -C "$root" status --porcelain 2>/dev/null | wc -l | tr -d ' ')"
  }
  for g in "$top"/*/.git; do
    [ -d "$g" ] || continue; r=${g%/.git}; grep -qxF -- "$r" <<<"$seen" && continue
    i=$((i + 1)); look "$r" > "$tmp/$i" 2>/dev/null &
    [ $((i % 8)) -eq 0 ] && wait
  done; wait
  echo; echo "No profile yet, in $top (unsaved: branches with commits on no remote; changed: files not committed):"
  [ -n "$online" ] || echo "Offline, so squash-merged branches are counted as unsaved; --online tells them apart."
  printf '%-34s %12s %9s %8s\n' project 'last commit' unsaved changed
  cat "$tmp"/[0-9]* 2>/dev/null | sort ;;

(tidy)
  what=$1; shift
  case "$what" in
  (branches)
    locate "$1"; [ -n "$isgit" ] || die "not a git repo"
    [ -n "$(default_branch)" ] || die "the default branch is not known, so nothing can be called merged: git remote set-head ${rem:-origin} --auto"
    prs=$(merged_prs); m=$(merged_branches)
    [ -n "$m" ] || { echo "no merged branches (one used in the last ${HO_UPKEEP_QUIET:-3} days is left alone)"; exit 0; }
    while read -r name sha; do
      a=$(archive_ref "$name" "$sha") || { echo "kept $name: could not archive it"; continue; }
      git -C "$root" branch -q -D -- "$name" >/dev/null &&
        echo "archived $name (undo: git -C $(q "$root") branch -- $(q "$name") $(q "$a"))"
    done <<<"$m" ;;
  (prune)
    # git keeps a worktree's commit, and what was staged in it, only as long as its record. A
    # commit made on no branch would be lost with it, so both are archived first.
    locate "$1"; [ -n "$isgit" ] || die "not a git repo"
    m=$(prunable); [ -n "$m" ] || { echo "no worktree records to prune"; exit 0; }
    while read -r sha w; do
      g=$(grep -lxF -- "$w/.git" "$common"/worktrees/*/gitdir | head -1); g=${g%/gitdir}
      [ -n "$g" ] || { echo "kept the record of $w: could not find it"; continue; }
      git --git-dir="$g" diff --cached --quiet 2>/dev/null ||
        sha=$(t=$(git --git-dir="$g" write-tree) && git -C "$root" commit-tree "$t" -p "$sha" -m "staged in $w, archived by upkeep") || { echo "kept the record of $w: its staged files could not be saved"; continue; }
      a=$(archive_ref "$(slug "${w##*/}")" "$sha") || { echo "kept the record of $w: could not archive its commit"; continue; }
      git -C "$root" worktree remove "$w" && echo "forgot $w (undo: git -C $(q "$root") worktree add --detach $(q "$w") $(q "$a"))"
    done <<<"$m" ;;
  (worktree)
    [ $# -gt 0 ] || die "which worktree?"
    prs=; asked=
    for w in "$@"; do
      [ -d "$w" ] || die "no such folder: $w"
      w=$(cd "$w" && pwd -P); locate "$w"
      [ -n "$isgit" ] && [ "$w" = "$dir_" ] && [ "$w" != "$root" ] || die "$w is not a linked worktree"
      [ "$asked" = "$root" ] || { prs=$(merged_prs); asked=$root; }
      s=$(worktree_state "$w"); [ "$s" = free ] || { echo "kept $w: $s"; continue; }
      b=$(git -C "$w" branch --show-current)
      [ -n "$b" ] || b=$(archive_ref "$(slug "${w##*/}")" "$(git -C "$w" rev-parse HEAD)") || { echo "kept $w: could not archive its commit"; continue; }
      git -C "$root" worktree remove "$w" && echo "removed $w (undo: git -C $(q "$root") worktree add $(q "$w") $(q "$b"))"
    done ;;
  (*) die "tidy what? branches, prune or worktree <path>" ;;
  esac ;;

(archive)
  [ $# -gt 0 ] || die "archive which files?"
  locate .; fs=()
  # $$ and a plain mkdir: two archives made in one second must not share a folder.
  to="${HO_UPKEEP_ARCHIVE:-$state/archive}/$(date +%Y-%m-%d_%H%M%S)-$$"
  for p in "$@"; do   # every path is judged before the first one moves
    there "$p" || die "no such file: $p. Nothing was moved."
    f="$(cd "$(dirname -- "$p")" && pwd -P)/$(basename -- "$p")"
    case "$f" in ("$dir_"/.git|"$dir_"/.git/*) die "$p is git's own. Nothing was moved." ;; (*/.|*/..) die "name $p by its path. Nothing was moved." ;;
      ("$dir_"/?*) ;; (*) die "$p is not inside $dir_. Nothing was moved." ;; esac
    # icase: on a Mac, readme.md is README.md.
    [ -n "$isgit" ] && [ -n "$(git -C "$dir_" ls-files -- ":(icase,literal)${f#"$dir_"/}" | head -1)" ] && die "$p is committed: git rm it on a branch, history keeps it. Nothing was moved."
    [ ! -L "$f" ] && [ -n "$(find "$f" -name .git -type f 2>/dev/null | head -1)" ] && die "$p is or holds a worktree or submodule, which git loses track of when it moves: use tidy worktree. Nothing was moved."
    for g in "${fs[@]}"; do case "$f/" in ("$g"/*) die "$p is named twice. Nothing was moved." ;; esac; case "$g/" in ("$f"/*) die "$p holds another path you named. Nothing was moved." ;; esac; done
    fs+=("$f")
  done
  mkdir -p "$(dirname "$to")" && mkdir "$to" && to=$(cd "$to" && pwd -P) || die "could not create $to. Nothing was moved."
  # from: the checkout, then each path in it, NUL between them, since a name can hold a newline.
  printf '%s\0' "$dir_" > "$to/from" || die "could not write to $to. Nothing was moved."
  for f in "${fs[@]}"; do
    rel=${f#"$dir_"/}
    printf '%s\0' "$rel" >> "$to/from" && mkdir -p "$(dirname "$to/files/$rel")" && mv -n "$f" "$to/files/$rel" && ! there "$f" ||
      die "could not move $rel. What moved before it comes back with: $self restore $(q "$to")"
    echo "archived $rel"
  done
  echo "undo: $self restore $(q "$to")" ;;

(restore)
  a=$1; [ -n "$a" ] || a=-
  [ -f "$a/from" ] || { locate .; a="${HO_UPKEEP_ARCHIVE:-$state/archive}/$a"; }
  [ -f "$a/from" ] || die "no such archive: $1. This project has: $(ls "$(dirname "$a")" 2>/dev/null | few 10)"
  a=$(cd "$a" && pwd -P); fs=()
  while IFS= read -r -d '' f; do fs+=("$f"); done < "$a/from"
  to=${fs[0]}; [ -d "$to" ] || die "the project folder $to is not there. Nothing was restored."
  for f in "${fs[@]:1}"; do there "$a/files/$f" && there "$to/$f" && die "$to/$f exists again. Nothing was restored."; done
  for f in "${fs[@]:1}"; do
    there "$a/files/$f" || continue   # the archive stopped before this one
    (umask 022; mkdir -p "$(dirname "$to/$f")") && mv -n "$a/files/$f" "$to/$f" && ! there "$a/files/$f" || die "stopped at $f; the rest is still in $a"
    echo "restored $f"
  done
  rm -f "$a/from"; find "$a" -depth -type d -empty -delete ;;

(channel)
  [ -n "$1" ] || die "which channel?"
  locate .; [ -f "$pf" ] || die "no profile: $self profile"
  jq -e --arg i "$1" 'any(.channels[]?; .id == $i)' "$pf" >/dev/null || die "no channel \"$1\" in $pf"
  tmp="$pf.$$"
  jq --arg i "$1" --arg v "$2" --arg d "$(date +%F)" '.channels |= map(if .id == $i then .reviewed = $d | (if $v != "" then .announced = $v else . end) else . end)' "$pf" > "$tmp" && mv "$tmp" "$pf" &&
    echo "$1: reviewed today${2:+, announced $2}" ;;

(*) sed -n '/^# Usage:/,/^# State/p' "$0" | sed '$d; s/^# \{0,1\}//'; [ -z "$cmd" ] || exit 1 ;;
esac
