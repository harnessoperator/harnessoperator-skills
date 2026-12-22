#!/usr/bin/env bash
# What a hostile page, an odd name or bad luck can do to /upkeep and /roadmap. Each test is a way
# in which an earlier draft lost work, ran a stranger's text, or reported "ok" for something it
# had not looked at. The everyday behaviour is in test-upkeep.sh.
# HOME is a temp dir and gh, npm, composer, curl and whois are stubs: nothing real is touched.
# Usage: bash tests/test-upkeep-safety.sh   (exit 0 = all pass). Needs bash, jq, git.
# UP=<other upkeep.sh> RM=<other roadmap.sh> tests another version: a new test must fail on the
# version it was written against.

REPO=$(cd "$(dirname "$0")/.." && pwd)
unset CLAUDE_CODE_SESSION_ID HO_UPKEEP_ARCHIVE HO_UPKEEP_QUIET HO_ROADMAP_NOW
SH=${SH:-bash}; UP=${UP:-$REPO/scripts/upkeep.sh}; RM=${RM:-$REPO/scripts/roadmap.sh}
pass=0; fail=0
check() { if eval "$2"; then pass=$((pass+1)); echo "PASS  $1"; else fail=$((fail+1)); echo "FAIL  $1"; [ -z "$DEBUG" ] || sed 's/^/      | /' <<<"$out"; fi; }
box=$(cd "$(mktemp -d)" && pwd -P); trap 'rm -rf "$box"' EXIT
export HOME="$box/home" GIT_CONFIG_NOSYSTEM=1 WEB="$box/web" GH="$box/gh" NPM="$box/npm"
mkdir -p "$HOME" "$box/bin" "$WEB" "$GH" "$NPM"
git config --global user.email t@example.com; git config --global user.name T
git config --global init.defaultBranch main; git config --global commit.gpgsign false
up() { "$SH" "$UP" "$@" 2>&1; }
has() { grep -qF -- "$1" <<<"$out"; }
line() { grep -E "^(FAIL|WARN|SKIP) $1 " <<<"$out"; }
ago() { jq -rn --argjson d "$1" 'now - $d * 86400 | strftime("%Y-%m-%d")'; }

cat > "$box/bin/curl" <<'STUB'
#!/usr/bin/env bash
o=; w=; while [ $# -gt 0 ]; do case "$1" in (-o) o=$2; shift ;; (-w) w=$2; shift ;; (-A|--max-time|--proto) shift ;; (-*) ;; (*) u=$1 ;; esac; shift; done
echo "$u" >> "$WEB/.asked"; [ -z "$w" ] || echo "$w" >> "$WEB/.formats"
p="$WEB/$(printf '%s' "$u" | tr '/:' '__')"
[ -n "$w" ] && { [ -f "$p" ] && cat "$p" > "${o:-/dev/null}"; printf 200; exit 0; }
[ -f "$p" ] && cat "$p" || exit 22
STUB
cat > "$box/bin/gh" <<'STUB'
#!/usr/bin/env bash
jqx=; for ((i=1;i<=$#;i++)); do [ "${!i}" = --jq ] && { j=$((i+1)); jqx=${!j}; }; done
[ -e "$GH/down" ] && [ "$1" != repo ] && exit 1
case "$1 $2 $*" in
  ("repo view"*) echo '{"description":"d","visibility":"PRIVATE","isArchived":false}' ;;
  ("pr list"*"--state merged"*) jq -r "$jqx" "$GH/merged.json" ;;
  ("api "*) exit 1 ;;
  (*) : ;;
esac
STUB
printf '#!/usr/bin/env bash\ncat "$NPM/$1.json" 2>/dev/null; exit "$(cat "$NPM/rc")"\n' > "$box/bin/npm"
printf '#!/usr/bin/env bash\ncat "$NPM/composer.json" 2>/dev/null || exit 100\n' > "$box/bin/composer"
printf '#!/usr/bin/env bash\necho "$1" >> "$WEB/.whois"; cat "$WEB/whois.$1" 2>/dev/null\n' > "$box/bin/whois"
chmod +x "$box"/bin/*; export PATH="$box/bin:$PATH"

# repo <name>: a pushed project on "GitHub", with origin/HEAD known. merged "<base> <sha>"...
repo() {
  mkdir -p "$box/$1"; cd "$box/$1" || exit 1; git init -q; echo '# r' > README.md; git add -A; git commit -qm init
  git init -q --bare "$box/github.com/acme/$2.git"; git remote add origin "$box/github.com/acme/$2.git"; git push -q origin HEAD 2>/dev/null; git fetch -q; git remote set-head origin -a >/dev/null
}
merged() { printf '%s\n' "$@" | jq -R 'split(" ") | {baseRefName: .[0], headRefName: "x", headRefOid: .[1]}' | jq -s . > "$GH/merged.json"; }
held() { [ -n "$(git for-each-ref --contains "$1" 2>/dev/null)" ]; }   # some ref keeps this commit
prof() { local f; f=$(up profile | tail -1); jq "$1" "$f" > "$box/t" && cp "$box/t" "$f"; }
undo() { sed -n 's/.*(undo: \(.*\))$/\1/p' <<<"$out"; }
back() { sed -n 's/^undo: .*restore /restore /p' <<<"$out"; }     # what archive printed, minus the installed path
put() { echo "$1" > "$2"; git add -A; git commit -qm "$2"; }
merged

# --- text from the web ---------------------------------------------------------------------------
repo web web; prof '.sites=["https://shop.example/"]'; echo hi > "$WEB/https___shop.example_"
printf '<urlset><url><loc>\n https://shop.example/%%output{>>notes.txt}</loc></url><url><loc>https://shop.example/[1-900]</loc></url><url><loc>http://192.168.0.1/admin</loc></url><url><loc>https://shop.example:x@evil.example/</loc></url><url><loc>file:///etc/passwd</loc></url></urlset>' > "$WEB/https___shop.example_sitemap.xml"
rm -f "$WEB/.asked" "$WEB/.formats"; out=$(up check --online)
check "sitemap: an address never becomes a curl format, which can write to any file" 'grep -qF "%output" "$WEB/.asked" && ! grep -vxF "%{http_code}" "$WEB/.formats"'
check "sitemap: only this site's own pages are asked" '! grep -qE "192\.168|evil|passwd" "$WEB/.asked"'
printf 'renewal date: 2099.01.01\n' > "$WEB/whois.com.pl"; prof '.sites=["https://sklep.com.pl/"]'; out=$(up check --online)
check "domain: the date of com.pl is not the date of sklep.com.pl" '! grep -qx com.pl "$WEB/.whois" && grep -qx sklep.com.pl "$WEB/.whois" && line site:domain:sklep.com.pl | grep -q ^SKIP'
prof '.sites=[]'

# --- branches --------------------------------------------------------------------------------------
export HO_UPKEEP_QUIET=0
repo twice twice; git checkout -qb fix; put one one; a=$(git rev-parse HEAD); git checkout -q main; merged "main $a"; up tidy branches >/dev/null
git checkout -qb fix; put two two; b=$(git rev-parse HEAD); git checkout -q main; merged "main $a" "main $b"; out=$(up tidy branches)
check "tidy branches: a second branch of the same name does not replace the first one's archive" 'held "$a" && held "$b" && ! git show-ref -q refs/heads/fix'
git branch 'x$(touch${IFS}PWNED)'; out=$(up tidy branches); eval "$(undo)"
check "tidy branches: a branch name with a command in it runs nothing when the undo is pasted" '[ ! -e PWNED ] && git show-ref -q --verify "refs/heads/x\$(touch\${IFS}PWNED)"'
git checkout -qb child; put c c; merged "parent $(git rev-parse HEAD)"; git checkout -q main; out=$(up check --online)
check "tidy branches: merged into another branch is not merged into main, but its work is on GitHub" '! line clean:branches | grep -qF child && ! line risk:unpushed >/dev/null'
merged; repo "Ann's shop" ann; git branch old; out=$(up tidy branches); eval "$(undo)" 2>/dev/null
check "an apostrophe in the project's path: the printed undo works" 'git show-ref -q refs/heads/old'
repo develop develop; git branch -m develop; git push -q origin develop; git remote set-head origin -d; git update-ref -d refs/remotes/origin/main; git checkout -qb wip; put w w
out=$(up tidy branches; up check); check "no known default branch: nothing is called merged, and that is said" 'git show-ref -q refs/heads/develop && has "SKIP clean:branches" && ! has "archived "'

# --- work with no copy --------------------------------------------------------------------------------
repo ahead ahead; git remote set-head origin -d; git update-ref -d refs/remotes/origin/main; git config --unset-all remote.origin.fetch; git config remote.origin.fetch '+refs/heads/none:refs/remotes/origin/none'
git update-ref refs/remotes/origin/main HEAD; for i in 1 2 3; do git commit -q --allow-empty -m $i; done; out=$(up check)
check "risk: unpushed commits on main are found when origin/HEAD is not set" 'line risk:unpushed | grep -qF "main (3)"'
git update-ref refs/remotes/origin/main HEAD; git worktree add -q --detach "$box/lone" main; ( cd "$box/lone" && put l l ); git checkout -qb 'a|b'; put p p; git checkout -q main; echo more >> README.md; out=$(up check)
check "risk: a commit in a worktree that is on no branch, and a branch named a|b" 'line risk:unpushed | grep -qF "a|b (1)" && line risk:unpushed | grep -qF "the worktree $box/lone (1)"'
check "risk: edits that were never committed" 'line risk:uncommitted | grep -qF "ahead (1)"'

# --- worktrees -----------------------------------------------------------------------------------------
repo trees trees; printf 'vendor/\ndist/\nnode_modules/\n' > .gitignore; echo d > config.ini; put i i; git push -q origin main; git fetch -q
for w in hidden skipped vendor dist inmod merging demo-2025 plain; do git worktree add -q -b "b-$w" "$box/t-$w" main; done
git config status.showUntrackedFiles no; echo n > "$box/t-hidden/chapter.txt"
git -C "$box/t-skipped" update-index --skip-worktree config.ini; echo mine > "$box/t-skipped/config.ini"
for d in vendor/lib node_modules/lib; do w=vendor; [ $d = vendor/lib ] || w=inmod; mkdir -p "$box/t-$w/$d"; ( cd "$box/t-$w/$d" && git init -q && put p p ); done
mkdir "$box/t-dist/dist" "$box/t-plain/node_modules"; echo signed > "$box/t-dist/dist/release.dmg"; touch "$(git -C "$box/t-merging" rev-parse --absolute-git-dir)/MERGE_HEAD"
prof '.keep=["t-demo-2025"]'; out=$(up tidy worktree "$box"/t-*)
check "tidy worktree: an untracked file that git's settings hide" '[ -f "$box/t-hidden/chapter.txt" ]'
check "tidy worktree: an edit git was told not to report" '[ -f "$box/t-skipped/config.ini" ]'
check "tidy worktree: a clone or a release in a folder that is usually rebuilt" '[ -d "$box/t-vendor/vendor/lib/.git" ] && [ -d "$box/t-inmod/node_modules/lib/.git" ] && [ -f "$box/t-dist/dist/release.dmg" ]'
check "tidy worktree: one in the middle of a merge; one on the keep list by its folder's name" '[ -d "$box/t-merging" ] && [ -d "$box/t-demo-2025" ]'
check "tidy worktree: one that holds nothing else still goes" '[ ! -e "$box/t-plain" ] && has "removed $box/t-plain"'
git config --unset status.showUntrackedFiles
mkdir "$box/p1" "$box/p2"; for i in 1 2; do git worktree add -q --detach "$box/p$i/my wt" main; ( cd "$box/p$i/my wt" && put $i w$i ); done
a=$(git -C "$box/p1/my wt" rev-parse HEAD); b=$(git -C "$box/p2/my wt" rev-parse HEAD); merged "main $a" "main $b"; out=$(up tidy worktree "$box/p1/my wt" "$box/p2/my wt")
check "tidy worktree: two on no branch, same folder name with a space: both commits are archived" '[ ! -e "$box/p1/my wt" ] && held "$a" && held "$b"'
eval "$(undo | head -1)" 2>/dev/null; check "tidy worktree: the printed undo brings that commit back" '[ -f "$box/p1/my wt/w1" ]'
merged; git worktree add -q --detach "$box/disk/wt" main; ( cd "$box/disk/wt" && put c c && echo s > staged && git add staged ); a=$(git -C "$box/disk/wt" rev-parse HEAD); mv "$box/disk" "$box/away"
out=$(up check); check "prune: a missing folder may be an unmounted disk, so it is asked, never done as safe" 'grep -A1 "^WARN clean:prune" <<<"$out" | grep -qF "fix (ask): on a disk that is not mounted" && ! has "fix (safe)"'
out=$(up tidy prune); check "tidy prune: the commit and the staged file are archived before git forgets them" 'held "$a" && git log --all --name-only --format= | grep -qx staged; [ $? = 0 ] && ! git worktree list | grep -qF "$box/disk/wt"'

# --- archive and restore --------------------------------------------------------------------------------
repo arch arch; echo first > notes.bak; out=$(up archive notes.bak); r1=$(back); echo second > notes.bak; out=$(up archive notes.bak); r2=$(back)
check "archive: the same file twice within a second: both copies are kept" '[ "$r1" != "$r2" ] && [ "$(cat "$HOME"/.claude/upkeep/*arch/archive/*/files/notes.bak | sort | paste -sd " " -)" = "first second" ]'
umask 022; mkdir -p old/site old/empty; echo x > old/site/index.html; chmod 755 old/site; nl=$'a\nb.bak'; echo q > "$nl"; ( mkdir old/lib && cd old/lib && git init -q && put z z && git pack-refs --all ); mkdir bare
out=$(up archive old "$nl" bare); eval "up $(back)" >/dev/null
check "restore: empty folders, modes, a nested repo and a name with a line break come back as they were" '[ -d old/empty ] && [ -d bare ] && [ "$(ls -ld old/site | cut -c1-10)" = drwxr-xr-x ] && [ "$(cat "$nl")" = q ] && [ "$(cd old/lib && git log --format=%s)" = z ]'
ln -s /old x.bak; out=$(up archive x.bak); ln -s /new x.bak; r=$(back); out=$(eval "up $r"); check "restore: a link that came back is not overwritten, even when it points nowhere" '[ "$(readlink x.bak)" = /new ] && has "exists again"'
out=$(up archive old/site old); check "archive: a folder and something inside it: refused, nothing moves" 'has "holds another path" && [ -f old/site/index.html ]'
git worktree add -q --detach .wt/x main; out=$(up archive .wt); check "archive: a folder that holds a worktree is refused" 'has "tidy worktree" && [ -f .wt/x/README.md ]'
if [ -e readme.md ]; then out=$(up archive readme.md); check "archive: a committed file named in other letter case (Mac disks)" 'has "is committed" && [ -f README.md ]'; fi
echo k > "it's.bak"; out=$(HO_UPKEEP_ARCHIVE="../else where" up archive "it's.bak"); r=$(back); out=$(cd "$box" && eval "up $r")
check "restore: the printed undo works from any folder, and without HO_UPKEEP_ARCHIVE" '[ -f "it'"'"'s.bak" ]'

# --- a check that did not run is never a pass --------------------------------------------------------------
repo tools tools; echo '{"dependencies":{"left":"1"}}' > package.json; echo '{}' > package-lock.json; echo '{}' > composer.lock; put t t; echo 1 > "$NPM/rc"
echo '{"error":{"code":"ENOTFOUND","summary":""}}' | tee "$NPM/audit.json" > "$NPM/outdated.json"; touch "$GH/down"; out=$(up check --online)
check "npm or Composer cannot reach the registry -> SKIP" 'line tech:audit | grep -q ^SKIP && line tech:outdated | grep -q ^SKIP && line tech:composer-audit | grep -q ^SKIP'
check "gh stops answering -> SKIP for pull requests, issues and CI" 'line github:prs | grep -q ^SKIP && line github:issues | grep -q ^SKIP && line github:ci | grep -q ^SKIP'
rm "$GH/down"; : > "$NPM/outdated.json"; out=$(up check --online); check "npm outdated fails and prints nothing -> SKIP" 'line tech:outdated | grep -q ^SKIP'
echo 0 > "$NPM/rc"; echo '{"metadata":{"vulnerabilities":{"critical":0,"high":0,"moderate":0,"low":0}}}' > "$NPM/audit.json"; echo '{"advisories":[]}' > "$NPM/composer.json"; out=$(up check --online)
check "both answer that all is well -> no finding" '! line "tech:.*" >/dev/null'
for u in git@github-work:acme/tools.git git@github.com-work:acme/tools https://github.com/acme/tools/ ssh://git@github.com:22/acme/tools.git; do git remote set-url origin "$u"; out=$(up check --online); line github:alerts >/dev/null || echo "$u"; done > "$box/missed"
check "GitHub is recognised behind an SSH alias, a trailing slash and a port" '[ ! -s "$box/missed" ]'
for u in git@gitlab.com:acme/tools.git git@github.acme.com:acme/tools.git; do git remote set-url origin "$u"; out=$(up check --online); line github | grep -q ^SKIP || echo "$u"; done > "$box/missed"
check "another host, or somebody's own GitHub, is said and not asked on github.com" '[ ! -s "$box/missed" ]'
prof '.sites="https://shop.example/" | .runtimes=["nodejs"]'; out=$(up check); check "a profile whose lists have the wrong shape stops the check and names them" 'has "sites, runtimes" && ! has " ok"'
repo names names; echo x > "żółć.bak"; mkdir docs; echo x > 'docs/a_(b).md'; echo '[x](nowhere.md)' > 'docs/my guide.md'; echo i > docs/a.png
printf '# r\n![i](docs/a.png?raw=true) [issues](../../issues) [w](docs/a_(b).md)\n' > README.md; git add docs README.md; git commit -qm d; out=$(up check)
check "a leftover whose name has accents" 'line clean:files | grep -qF "żółć.bak"'
check "docs: a dead link in a file whose name has a space; GitHub-style links are not dead" 'line docs:links | grep -qF "docs/my guide.md links to nowhere.md" && line docs:links | grep -qF "1 link "'
up profile >/dev/null; up check >/dev/null; check "due: a user who only checks offline is not told \"never checked\"" '[ -z "$(up due)" ]'
repo pair/my-app one; prof '.keep=["theirs"] | .status="archived"'; one=$(up profile); repo pair/my/app two; out=$(up check)
check "two projects whose paths make the same folder name do not share a profile" 'has "No profile yet" && has "· active ·" && [ "$(up profile | tail -1)" != "$one" ] && [ "$(up profile)" = "$(up profile)" ] && [ "$(cd ../../my-app && up profile)" = "$one" ]'

# --- roadmap -----------------------------------------------------------------------------------------------
d="$box/road"; mkdir "$d"; t=$(ago 1); rd() { "$SH" "$RM" "$1" "$d" 2>&1; }
r() { { printf '# Roadmap\n\nReviewed: %s\n\n' "${rev:-$t}"; cat "$box/in"; } > "$d/ROADMAP.md"; out=$(rd check); }
printf '## Now:\n### R1 — a\n### R2 — b\n### R3 — c\n### R4 — d\n## Next:\n## Later:\n' > "$box/in"; r
check "roadmap: \"## Now:\" hides nothing" 'has "4 items in Now" && has "in Now without: why done-when since"'
printf '## Now\n### R1 — a\n- Why: x\n- Done when: y\n- Since: %s\n### R2: b\n- **why:** x\n- **done when:** y\n- **since:** %s\n### R3 — c\n* why:\n  two customers asked\n* done when: y\n* since: %s\n## Next\n### R4 — d\n- why:\n  - two customers asked\n## Later\n' "$t" "$t" "$t" > "$box/in"; r
check "roadmap: capitals, bold, stars and a reason on the next line are all fine" 'has "0 fail, 0 warn"'
printf '## Now\n### R1 — a\n- why: x\n- done when: y\n- since: %s\n## Next\n### R2 — b\n- why: x\n## Later\n## Not doing\n- R2 · z: no\n## Shipped\n- R1 · %s · old\n' "$t" "$t" > "$box/in"; r
check "roadmap: an id used again after it shipped or was dropped" 'has "used twice: R1 R2"'
rev=2062-12-22; printf '## Now\n### R1 — a\n- why: x\n- done when: y\n- since: 9999-99-99\n## Next\n## Later\n- R2 · added 2062-01-01 · b\n' > "$box/in"; r; rev=
check "roadmap: dates that do not exist or have not come" 'has "has not come yet" && has "since is 9999-99-99" && line roadmap:R2 >/dev/null'
printf '## Now\n### R08 — files on Cloudflare R2, from an R740 server\n## Next\n## Later\n' > "$box/in"; r
check "roadmap next: reads ids where items start, R08 included" '[ "$(rd next)" = R9 ]'
( cd "$d" && git init -q && printf '## Now\n## Next\n## Later\n- R12 · added %s · x\n' "$t" > ROADMAP.md && git add -A && git commit -qm r && printf '## Now\n## Next\n## Later\n- R3 · added %s · y\n' "$t" > ROADMAP.md && git commit -qam drop )
check "roadmap next: an id that left the file is not given out again" '[ "$(rd next)" = R13 ]'

echo; echo "passed $pass, failed $fail"
[ $fail -eq 0 ]
