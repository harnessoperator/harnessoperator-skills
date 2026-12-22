#!/usr/bin/env bash
# Black-box tests for scripts/upkeep.sh and scripts/roadmap.sh (/upkeep and /roadmap), and for
# the one line hooks/checkpoint.sh adds when a check is overdue.
# HOME is a temp dir, the remote is a local bare repo, and gh, npm, curl and openssl are stubs
# first on PATH, so nothing real is read, changed or asked over the network.
# Usage: bash tests/test-upkeep.sh   (exit 0 = all pass). Needs bash, jq, git, openssl.

REPO=$(cd "$(dirname "$0")/.." && pwd)
unset CLAUDE_CODE_SESSION_ID HO_UPKEEP_ARCHIVE HO_UPKEEP_QUIET HO_ROADMAP_NOW
SH=${SH:-bash}
pass=0; fail=0
check() { if eval "$2"; then pass=$((pass+1)); echo "PASS  $1"; else fail=$((fail+1)); echo "FAIL  $1"; [ -z "$DEBUG" ] || sed 's/^/      | /' <<<"$out"; fi; }
box=$(cd "$(mktemp -d)" && pwd -P); trap 'rm -rf "$box"' EXIT
export HOME="$box/home" GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$box/bin"
git config --global user.email t@example.com; git config --global user.name T
git config --global init.defaultBranch main; git config --global commit.gpgsign false
export PATH="$box/bin:$PATH"
UP="$REPO/scripts/upkeep.sh"; RM="$REPO/scripts/roadmap.sh"
up() { "$SH" "$UP" "$@" 2>&1; }
has() { grep -qF -- "$1" <<<"$out"; }
line() { grep -E "^(FAIL|WARN|SKIP) $1 " <<<"$out"; }   # the finding with this id
ago() { jq -rn --argjson d "$1" 'now - $d * 86400 | strftime("%Y-%m-%d")'; }

# --- stubs ---------------------------------------------------------------------------------
# curl: serves $box/web/<url with / as _>; a missing file is a 404. Supports the two shapes the
# script uses: a body on stdout, and -w '%{http_code}...' with -o.
cat > "$box/bin/curl" <<'STUB'
#!/usr/bin/env bash
o=; w=; f=; while [ $# -gt 0 ]; do case "$1" in (-o) o=$2; shift ;; (-w) w=$2; shift ;; (-A|--max-time|--proto) shift ;; (-f*) f=1 ;; (-*) ;; (*) u=$1 ;; esac; shift; done
echo "$u" >> "$WEB/.asked"; [ -z "$w" ] || echo "$w" >> "$WEB/.formats"
p="$WEB/$(printf '%s' "$u" | tr '/:' '__')"; code=404; [ -f "$p" ] && code=200
if [ -n "$w" ]; then { [ $code = 200 ] && cat "$p"; } > "${o:-/dev/null}"; printf "$(printf '%s' "$w" | sed "s/%{http_code}/$code/")"; exit 0; fi
[ $code = 200 ] && cat "$p" || exit 22
STUB
cat > "$box/bin/gh" <<'STUB'
#!/usr/bin/env bash
jqx=; for ((i=1;i<=$#;i++)); do [ "${!i}" = --jq ] && { j=$((i+1)); jqx=${!j}; }; done
[ -e "$GH/down" ] && [ "$1" != repo ] && exit 1
case "$1 $2 $*" in
  ("repo view"*) cat "$GH/repo.json" ;;
  ("pr list"*"--state merged"*) jq -r "$jqx" "$GH/merged.json" ;;
  ("pr list"*) jq -r "$jqx" "$GH/prs.json" ;;
  ("issue list"*) jq -r "$jqx" "$GH/issues.json" ;;
  ("run list"*) jq -r "$jqx" "$GH/runs.json" ;;
  ("api "*) exit 1 ;;
esac
STUB
cat > "$box/bin/npm" <<'STUB'
#!/usr/bin/env bash
cat "$NPM/$1.json"; exit "$(cat "$NPM/rc" 2>/dev/null || echo 0)"
STUB
cat > "$box/bin/composer" <<'STUB'
#!/usr/bin/env bash
cat "$NPM/composer.json" 2>/dev/null || exit 100
STUB
cat > "$box/bin/whois" <<'STUB'
#!/usr/bin/env bash
echo "$1" >> "$WEB/.whois"; cat "$WEB/whois.$1" 2>/dev/null
STUB
real_openssl=$(command -v openssl)
cat > "$box/bin/openssl" <<STUB
#!/usr/bin/env bash
[ "\$1" = s_client ] && { cat "\$CERT"; exit 0; }
exec "$real_openssl" "\$@"
STUB
chmod +x "$box"/bin/*
export WEB="$box/web" GH="$box/gh" NPM="$box/npm" CERT="$box/cert-ok.pem"; mkdir -p "$WEB" "$GH" "$NPM"
for f in merged prs issues runs; do echo '[]' > "$GH/$f.json"; done
echo '{"description":"A shop. 3 plans.","homepageUrl":"https://shop.example/","visibility":"PRIVATE","isArchived":false}' > "$GH/repo.json"
openssl req -x509 -newkey rsa:2048 -nodes -keyout /dev/null -out "$box/cert-ok.pem" -days 200 -subj /CN=shop.example 2>/dev/null
openssl req -x509 -newkey rsa:2048 -nodes -keyout /dev/null -out "$box/cert-old.pem" -days 5 -subj /CN=shop.example 2>/dev/null
web() { cat > "$WEB/$(printf '%s' "$1" | tr '/:' '__')"; }

# A healthy project: pushed, documented, with a roadmap. Spaces in the path on purpose. The
# remote is a local folder whose path reads like a GitHub URL, so the gh stub is asked.
git init -q --bare "$box/github.com/acme/shop.git"
P="$box/My Code/shop"; mkdir -p "$P/docs" "$P/src"; cd "$P" && git init -q
git remote add origin "$box/github.com/acme/shop.git"
echo x > src/a.js; echo y > src/b.js
printf '# Shop\n\nThe shop has 3\nplans. See [guide](docs/guide.md) and `src/a.js`.\n' > README.md
echo '# Guide' > docs/guide.md
road() { cat <<R
# Roadmap

Reviewed: ${1:-$(ago 3)}

## Now
### R1 — Checkout loses the basket
- why: 4 support mails this month
- done when: basket survives a reload
- since: ${2:-$(ago 5)}

## Next
### R2 — Search is slow
- why: 3 s on a phone

## Later
- R3 · added ${3:-$(ago 20)} · Gift cards

## Not doing
- An app: nobody asked ($(ago 20))

## Shipped
- R0 · $(ago 30) · Prices show tax
R
}
road > ROADMAP.md
git add -A && git commit -qm init && git push -q origin main 2>/dev/null && git fetch -q && git remote set-head origin main
slug=$(printf '%s' "$P" | sed 's#[^A-Za-z0-9]#-#g'); S="$HOME/.claude/upkeep/$slug"

# --- check: a healthy project, no side effects ----------------------------------------------
check "scripts: executable, bash -n" '[ -x "$UP" ] && [ -x "$RM" ] && bash -n "$UP" && bash -n "$RM"'
out=$(up check)
check "check: a healthy project has no FAIL and no WARN, and says it was offline" 'has "0 fail, 0 warn" && has "offline: sites, GitHub"'
check "check: without a profile nothing is written, and the gap is said" '[ ! -e "$HOME/.claude/upkeep" ] && has "No profile yet"'
check "check: offline asks nothing over the network" '[ ! -e "$WEB/.asked" ]'
check "check: an unknown option and a missing folder fail" '! up check --onlin >/dev/null && ! up check /nope/x >/dev/null'

# --- risk ------------------------------------------------------------------------------------
git checkout -qb only-here; echo z > src/c.js; git add -A; git commit -qm c; git checkout -q main
out=$(up check)
check "risk: a branch whose commits are on no remote -> FAIL with its count" 'line risk:unpushed | grep -qF "only-here (1)"'
jq -n --arg o "$(git rev-parse only-here)" '[{baseRefName:"main",headRefOid:$o}]' > "$GH/merged.json"
out=$(HO_UPKEEP_QUIET=0 up check --online)
check "risk: squash-merged (a merged PR ends in exactly this commit) -> not at risk, and offered for tidying" '! has risk:unpushed && line clean:branches | grep -qF "only-here"'
echo '[{"baseRefName":"main","headRefOid":"0000000000000000000000000000000000000000"}]' > "$GH/merged.json"
out=$(up check --online)
check "risk: a merged pull request that ends in another commit -> still at risk, never tidied" 'line risk:unpushed | grep -qF "only-here (1)" && ! line clean:branches >/dev/null'
git init -q "$box/solo"; ( cd "$box/solo"; echo '# s' > README.md; git add -A; git commit -qm a )
out=$(up check "$box/solo"); check "risk: no remote at all -> FAIL" 'has "FAIL risk:remote"'
mkdir "$box/plain"; echo hi > "$box/plain/notes.bak"
out=$(up check "$box/plain")
check "not a git repo: said as SKIP, leftovers still found" 'line risk:git >/dev/null && line clean:files | grep -qF notes.bak'

# --- tidy branches ---------------------------------------------------------------------------
git branch old-work; git branch keep-me; git branch in-use; git worktree add -q "$box/wt-use" in-use
up profile >/dev/null; jq '.keep=["keep-me"]' "$S/profile.json" > "$box/t" && mv "$box/t" "$S/profile.json"
out=$(up tidy branches); check "tidy branches: one used in the last three days is left alone" 'has "no merged branches" && git show-ref -q refs/heads/old-work'
git branch develop; out=$(HO_UPKEEP_QUIET=0 up tidy branches); sha=$(git rev-parse main); arc="refs/archive/$(date +%F)/old-work-${sha:0:7}"
check "tidy branches: only merged ones go; main, develop, kept, checked-out and unmerged ones stay" '[ "$(git branch --format="%(refname:short)" | sort | paste -sd " " -)" = "develop in-use keep-me main only-here" ]'
check "tidy branches: archived, not deleted; the printed undo brings it back" '[ "$(git rev-parse "$arc")" = "$sha" ] && eval "$(sed -n "s/.*(undo: \(.*\))/\1/p" <<<"$out" | head -1)" && git show-ref -q refs/heads/old-work'
check "tidy branches: archived refs are not listed as branches or unpushed work" 'git update-ref refs/archive/x/y only-here && ! git branch -a | grep -q archive'

# --- worktrees -------------------------------------------------------------------------------
echo .env > .gitignore; echo node_modules >> .gitignore; git add -A; git commit -qm ign; git push -q origin main; git fetch -q
echo A=1 > .env
for w in free same diff dirty ahead; do git worktree add -q --detach "$box/wt-$w" main; done
mkdir "$box/wt-free/node_modules"; echo A=1 > "$box/wt-same/.env"; echo A=2 > "$box/wt-diff/.env"; echo n > "$box/wt-dirty/new.txt"
( cd "$box/wt-ahead" && echo q > q && git add q && git commit -qm q )
out=$(up check)
check "worktrees: used in the last three days -> left alone" '! has clean:worktrees'
export HO_UPKEEP_QUIET=0
out=$(up check)
fix=$(grep -A1 "^WARN clean:worktrees " <<<"$out" | tail -1)
check "worktrees: merged, clean, holding only rebuilt or identical files -> offered" 'grep -qF "wt-free" <<<"$fix" && grep -qF "wt-same" <<<"$fix"'
check "worktrees: changes or unmerged commits -> never offered" '! grep -qE "wt-(dirty|ahead|diff)" <<<"$fix"'
check "worktrees: an ignored file that exists nowhere else -> named, not offered" 'line clean:worktree-files | grep -qF "wt-diff (.env)"'
out=$(up tidy worktree "$box/wt-free" "$box/wt-diff" "$box/wt-dirty")
check "tidy worktree: removes the free one, keeps the others and says why" '[ ! -e "$box/wt-free" ] && [ -f "$box/wt-diff/.env" ] && [ -f "$box/wt-dirty/new.txt" ] && has "exist nowhere else: .env" && has "uncommitted or untracked"'
check "tidy worktree: the printed undo works" 'eval "$(sed -n "s/^removed.*(undo: \(.*\))/\1/p" <<<"$out")" 2>/dev/null; [ -f "$box/wt-free/README.md" ]'
check "tidy worktree: refuses the main checkout" '! up tidy worktree "$P" >/dev/null && [ -f "$P/README.md" ]'
mkdir -p "$HOME/.claude/hooks/harnessoperator"; echo "$box/wt-same" > "$HOME/.claude/hooks/harnessoperator/source"
out=$(up tidy worktree "$box/wt-same"); check "tidy worktree: keeps the checkout these skills were installed from" '[ -e "$box/wt-same" ] && has "installed from it"'
git worktree lock "$box/wt-free"; out=$(up tidy worktree "$box/wt-free"); check "tidy worktree: keeps a locked one" '[ -e "$box/wt-free" ] && has locked'
unset HO_UPKEEP_QUIET
out=$(cd "$box/wt-use" && up profile); check "a worktree shares its main checkout's profile" '[ "$out" = "$S/profile.json" ]'

# --- leftovers: archive and restore -----------------------------------------------------------
mkdir -p "tmp dir"; echo one > "tmp dir/a b.bak"; echo two > notes.orig
out=$(up check); check "leftovers: untracked ones are listed" 'line clean:files | grep -qF "tmp dir/a b.bak"'
out=$(up archive "tmp dir/a b.bak" README.md)
check "archive: a committed file is refused, and then nothing at all is moved" 'has "is committed" && [ -f "tmp dir/a b.bak" ]'
check "archive: outside the project, .git and a missing file are refused" '! up archive "$box/plain/notes.bak" >/dev/null && ! up archive .git/config >/dev/null && ! up archive nope.bak >/dev/null && [ -f "$box/plain/notes.bak" ] && [ -f .git/config ]'
out=$(up archive "tmp dir/a b.bak" notes.orig); st=$(sed -n 's/^undo: .*restore //p' <<<"$out"); st=${st##*/}
check "archive: moved out, content kept, owner-only" '[ ! -e notes.orig ] && [ "$(cat "$S/archive/$st/files/tmp dir/a b.bak")" = one ] && [ "$(ls -ld "$S/archive/$st" | cut -c5-10)" = "------" ]'
echo mine > notes.orig; out=$(up restore "$st")
check "restore: never overwrites a file that came back" 'has "exists again" && [ "$(cat notes.orig)" = mine ] && [ ! -e "tmp dir/a b.bak" ]'
rm notes.orig; up restore "$st" >/dev/null
check "restore: everything back in place, the empty archive is gone" '[ "$(cat notes.orig)" = two ] && [ "$(cat "tmp dir/a b.bak")" = one ] && [ ! -e "$S/archive/$st" ]'
check "restore: an unknown stamp fails" '! up restore 2001-01-01_000000 >/dev/null && ! up restore >/dev/null'
rm -rf "tmp dir" notes.orig
echo log > debug.log; git add -f debug.log; git commit -qm log; out=$(up check)
check "leftovers: a committed one is named separately" 'line clean:tracked | grep -qF debug.log'
git rm -q debug.log; git commit -qm rm

# --- docs ------------------------------------------------------------------------------------
git rm -q src/b.js; git commit -qm "rm b"
printf '\nUses `src/b.js`, `config/example.yml` and [gone](docs/gone.md).\n\n```md\n[sample](docs/sample.md)\n```\n' >> README.md; git commit -qam docs
out=$(up check)
check "docs: a file the repo once had and lost -> FAIL" 'line docs:paths | grep -qF "README.md names src/b.js"'
check "docs: a path that never existed is an example, not a fault" '! has config/example.yml'
check "docs: a dead link -> FAIL; one in a code block is a sample" 'line docs:links | grep -qF "docs/gone.md" && ! has sample.md'
mkdir -p lib/src; echo b > lib/src/b.js; git add -A; git commit -qm back; out=$(up check)
check "docs: a file of that path still in a subfolder -> not stale" '! line docs:paths >/dev/null'
git checkout -q -- . ; printf '# Shop\n\nThe shop has 3\nplans.\n' > README.md; git commit -qam readme
git tag deploy-abc; out=$(up check); check "docs: a deploy tag is not a release" '! has docs:changelog && ! has docs:release'
GIT_COMMITTER_DATE="$(ago 60)T12:00:00Z" git commit -q --allow-empty -m old --date "$(ago 60)T12:00:00Z"; git tag v1.0.0
for i in 1 2 3 4 5 6; do git commit -q --allow-empty -m "c$i"; done; git push -q origin main; git fetch -q
out=$(up check); check "docs: tagged releases and no changelog -> WARN; old release with new commits -> WARN" 'line docs:changelog | grep -qF "no CHANGELOG.md" && line docs:release | grep -qF "6 commits since v1.0.0, 60 days"'
printf '# Changelog\n\n## Unreleased\n\n## 1.0.0\n- a\n' > CHANGELOG.md; out=$(up check)
check "docs: an empty Unreleased after many commits -> WARN" 'line docs:changelog | grep -qF "nothing under Unreleased"'
printf '# Changelog\n\n## Unreleased\n- b\n' > CHANGELOG.md; git add -A; git commit -qm cl; git push -q origin main; git fetch -q

# --- facts ----------------------------------------------------------------------------------
echo '{"plans":[1,2,3]}' > plans.json
echo '<p>choose from <b>3</b> plans</p>' | web https://shop.example/pricing
prof() { jq "$1" "$S/profile.json" > "$box/t" && mv "$box/t" "$S/profile.json"; }
prof '.facts=[{id:"plans",cmd:"jq \".plans|length\" plans.json",places:[{file:"README.md",re:"([0-9]+) plans"},{url:"https://shop.example/pricing",re:"from ([0-9]+) plans"},{github:"description",re:"([0-9]+) plans"}]}]'
out=$(up check --online)
check "facts: all places agree (wrapped line, tags inside the phrase, GitHub) -> no finding" '! grep -qE "^(FAIL|WARN|SKIP) fact" <<<"$out"'
echo '{"plans":[1,2,3,4]}' > plans.json; out=$(up check --online)
check "facts: the project moved on -> each place that lags is a FAIL with both values" '[ "$(grep -c "^FAIL fact:plans@.*says 3; the truth is 4" <<<"$out")" = 3 ]'
out=$(up check); check "facts: offline checks files and says the rest was skipped" 'has "FAIL fact:plans@README.md" && has "SKIP fact:plans@https://shop.example/pricing"'
prof '.facts=[{id:"a",value:"4",places:[{file:"README.md",re:"([0-9]+) robots"},{file:"nope.md",re:"x"},{file:"README.md",re:"("}]},{id:"b",cmd:"false",places:[]}]'
out=$(up check)
check "facts: a pattern that matches nothing WARNs; a missing file, a broken pattern and an empty source FAIL" 'line fact:a@README.md | grep -q "^WARN.*nothing matches" && line fact:a@nope.md | grep -qF "file is gone" && line fact:a@README.md | grep -qF "not a regular expression" && line fact:b | grep -qF "gives nothing"'
prof '.facts=[]'; echo '{"plans":[1,2,3]}' > plans.json; git add -A; git commit -qm plans; git push -q origin main; git fetch -q
out=$(up check); check "facts: an empty list is said, not passed over" 'has "SKIP facts"'

# --- sites ----------------------------------------------------------------------------------
prof '.sites=["https://www.shop.example/"]'
yr=$(date +%Y)
echo "<footer>© 2019–$yr Shop</footer>" | web https://www.shop.example/
printf '<urlset><url><loc>https://www.shop.example/</loc></url>\n<url><loc>https://www.shop.example/gone</loc></url></urlset>' | web https://www.shop.example/sitemap.xml
rdap() { jq -n --arg d "$(ago "$1")T00:00:00Z" '{events:[{eventAction:"registration",eventDate:"2001-01-01T00:00:00Z"},{eventAction:"expiration",eventDate:$d}]}' | web https://rdap.org/domain/shop.example; }
rdap -300; out=$(up check --online)
check "sites: up, valid certificate, domain found one label up, current year in a range -> only the dead page" '[ "$(grep -cE "^(FAIL|WARN|SKIP) site" <<<"$out")" = 1 ] && line site:pages:www.shop.example | grep -qF "1 of 2 sitemap pages" && has "404 https://www.shop.example/gone"'
rdap -20; printf 'Contact: mailto:a@b.c\nExpires: %sT00:00:00Z\n' "$(ago 2)" | web https://www.shop.example/.well-known/security.txt
out=$(CERT="$box/cert-old.pem" up check --online)
check "sites: certificate, domain and security.txt running out -> FAIL each" 'line site:cert:www.shop.example >/dev/null && line site:domain:www.shop.example | grep -qE "in (19|20|21) days" && line site:security.txt:www.shop.example >/dev/null'
rm "$WEB"/*rdap.org*; out=$(up check --online); out2=$out
printf 'Domain: shop.example\nrenewal date:          %s 14:00:00\n' "$(ago -10 | tr - .)" > "$WEB/whois.shop.example"; out=$(up check --online); rm "$WEB/whois.shop.example"
check "sites: no registry service -> whois is asked; neither knows -> SKIP" 'line site:domain:www.shop.example | grep -qE "^FAIL.* in (9|10|11) days" && grep -q "^SKIP site:domain:www.shop.example" <<<"$out2"'
rm "$WEB"/*shop.example_; out=$(up check --online); check "sites: a page that does not answer -> FAIL with the code" 'line site:www.shop.example | grep -qF "answers 404"'
check "sites: requests carry no project or user name" '! grep -vE "shop\.example|rdap\.org|endoflife\.date" "$WEB/.asked"'
prof '.sites=[]'

# --- technology ------------------------------------------------------------------------------
echo '{"dependencies":{"left":"1"}}' > package.json; out=$(up check)
check "tech: dependencies without a lockfile -> FAIL" 'has "FAIL tech:lockfile"'
echo '{}' > package-lock.json
echo '{"metadata":{"vulnerabilities":{"critical":1,"high":1,"moderate":2,"low":0}},"vulnerabilities":{"left":{"name":"left","severity":"high"}}}' > "$NPM/audit.json"
echo '{"left":{"current":"1.0.0","wanted":"1.2.0","latest":"3.0.0"},"right":{"wanted":"1.0.1","latest":"1.0.1"}}' > "$NPM/outdated.json"
out=$(up check --online)
check "tech: high advisories -> FAIL with names; packages behind -> WARN, majors named" 'line tech:audit | grep -qF "2 high or critical advisories (2 lower): left" && line tech:outdated | grep -qF "2 packages behind, 1 by a major version: left"'
echo '{"metadata":{"vulnerabilities":{"critical":0,"high":0,"moderate":0,"low":0}}}' > "$NPM/audit.json"; echo '{}' > "$NPM/outdated.json"
out=$(up check --online); check "tech: nothing behind, no advisories -> no finding" '! grep -qE "^(FAIL|WARN) tech" <<<"$out"'
rm package.json package-lock.json; echo flask > requirements.txt; echo 22 > .nvmrc
prof '.runtimes=[{product:"nodejs",cycle:"22",file:".nvmrc"},{product:"php",cycle:"7.4"},{product:"ruby",cycle:"9"},{product:"go",cycle:"1.9",file:".nvmrc"}]'
jq -n --arg d "$(ago -60)" '{result:{isEol:false,eolFrom:$d}}' | web https://endoflife.date/api/v1/products/nodejs/releases/22
echo '{"result":{"isEol":true,"eolFrom":"2022-11-28"}}' | web https://endoflife.date/api/v1/products/php/releases/7.4
out=$(up check --online)
check "tech: a runtime past support FAILs, one ending within 120 days WARNs, an unknown one is SKIP" 'line tech:runtime:php | grep -qF "out of support since 2022-11-28" && line tech:runtime:nodejs | grep -q "^WARN.*loses support" && line tech:runtime:ruby | grep -q ^SKIP'
check "tech: a profile that names a version the file does not -> WARN" 'line tech:runtime:go | grep -qF "does not mention 1.9"'
check "tech: an ecosystem with no built-in check is said" 'line tech:requirements.txt | grep -q ^SKIP'
rm requirements.txt .nvmrc; prof '.runtimes=[]'

# --- GitHub, channels -------------------------------------------------------------------------
jq -n --arg o "$(ago 30)T00:00:00Z" --arg n "$(ago 1)T00:00:00Z" '[{number:7,title:"Old one",createdAt:$o},{number:8,title:"Fresh",createdAt:$n}]' > "$GH/prs.json"
jq -n --arg o "$(ago 30)T00:00:00Z" '[{number:3,title:"Nobody answered",createdAt:$o,comments:[]},{number:4,title:"Answered",createdAt:$o,comments:[{}]}]' > "$GH/issues.json"
jq '.visibility="PUBLIC"' "$GH/repo.json" > "$box/t" && cp "$box/t" "$GH/repo.json"
out=$(up check --online)
check "github: old pull requests and unanswered issues, not the fresh or answered ones" 'line github:prs | grep -qF "#7 Old one" && ! has Fresh && line github:issues | grep -qF "#3 Nobody" && ! has "#4 "'
t() { jq -nc --arg w "$1" --arg c "$2" --arg d "$(ago "$3")T00:00:00Z" '{workflowName:$w,conclusion:$c,createdAt:$d}'; }
{ t test failure 1; t test success 9; t docs success 1; t docs failure 9; t slow "" 0; } | jq -s . > "$GH/runs.json"; out2=$out; out=$(up check --online)
check "github: a workflow whose newest finished run on the default branch failed -> FAIL; a recovered or running one does not count" 'line github:ci | grep -qF "failed: test (" && ! line github:ci | grep -qE "docs|slow"'
echo '[]' > "$GH/runs.json"; out=$out2
check "github: a public repo without licence or SECURITY.md -> WARN; alerts that cannot be read -> SKIP" 'has "WARN github:license" && has "WARN github:security" && line github:alerts | grep -q ^SKIP'
prof '.channels=[{id:"x",url:"u"},{id:"li",url:"u",reviewed:"'"$(ago 100)"'",announced:"v0.9"},{id:"dir",url:"u",reviewed:"'"$(ago 100)"'",every_days:365,announced:"never"}]'
out=$(up check)
check "channels: never reviewed, overdue, and a release not told there" 'line channel:x | grep -qF "never reviewed" && line channel:li | grep -qF "100 days ago (every 90)" && line channel:li:news | grep -qF "v1.0.0 was not announced there (last: v0.9)" && ! has channel:dir'
out=$(up channel x v1.0.0); up channel li >/dev/null; out2=$out; out=$(up check)
check "channel <id> [version]: stamps today; without a version the news stays open" 'grep -qF "announced v1.0.0" <<<"$out2" && ! line "channel:x.*" >/dev/null && ! line channel:li >/dev/null && line channel:li:news >/dev/null && ! up channel nope >/dev/null'
prof '.channels=[]'

# --- since last time, due, all, status --------------------------------------------------------
rm -rf "$S/checks"; echo j > j.bak; up check --online >/dev/null; rm j.bak; echo "[k](k.md)" >> README.md; git commit -qam k; sleep 1
out=$(up check --online)
check "since last time: what was fixed and what is new" 'grep -E "^since " <<<"$out" | grep -qF "fixed: clean:files · new: docs:links"'
sleep 1; out=$(up check); check "since last time: an offline run is not compared with an online one" '! grep -q "^since " <<<"$out"'
git push -q origin main; git fetch -q
check "due: checked today -> silent" '[ -z "$(up due)" ]'
for f in "$S"/checks/*.txt; do touch -t "$(jq -rn 'now - 45*86400 | strftime("%Y%m%d%H%M")')" "$f"; done
check "due: 45 days with every_days 30 -> one line; a project with no profile -> silent" 'up due | grep -qF "last checked 45 days ago (every 30)" && [ -z "$(cd "$box/solo" && up due)" ]'
cp "$REPO/hooks/checkpoint.sh" "$UP" "$HOME/.claude/hooks/harnessoperator/"
start() { jq -nc --arg c "$1" '{hook_event_name:"SessionStart",source:"startup",session_id:"u1",cwd:$c}' | "$SH" "$HOME/.claude/hooks/harnessoperator/checkpoint.sh"; }
check "session start: an overdue project gets the line, another project gets nothing" 'start "$P" | jq -r .hookSpecificOutput.additionalContext | grep -qF "Upkeep is due" && [ -z "$(start "$box/solo")" ]'
out=$(up all "$box/My Code"); check "all: a project with its status, last check and due mark" 'grep -qE "^shop +active +$(date +%F) +[0-9]+ +[0-9]+ *$" <<<"$out"'
out=$(up all "$box"); check "all <folder>: repos with no profile are listed; linked worktrees are not" 'grep -qE "^solo +0d +no remote +0" <<<"$out" && ! grep -q "^wt-" <<<"$out"'
prof '.status="paused"'; out=$(up check); check "status paused: only what can be lost or run out" 'line risk:unpushed >/dev/null && ! line "(docs|roadmap|fact|channel).*" >/dev/null && ! has "since "'
prof '.status="archived"'; out=$(up check --online)
check "status archived: only that it says so, here and on GitHub; never due" 'has "WARN docs:retired" && has "WARN github:archive" && ! line "clean.*" >/dev/null && [ -z "$(up due)" ]'
prof '.status="stable"'; rm ROADMAP.md; out=$(up check); check "status stable: no roadmap is expected" '! has roadmap:'; git checkout -q ROADMAP.md
prof '.status="sleepy"'; check "an unknown status fails and names the four" 'up check | grep -qF "active, stable, paused or archived"'
echo '{' > "$S/profile.json"; check "a profile that is not JSON stops the check" '! up check >/dev/null'
rm "$S/profile.json"

# --- roadmap.sh ------------------------------------------------------------------------------
rd() { "$SH" "$RM" "$@" 2>&1; }
out=$(rd check); rc=$?; check "roadmap: a good one passes, with its counts" '[ $rc -eq 0 ] && has "0 fail, 0 warn · now 1, next 1, later 1"'
check "roadmap next: one past the highest id anywhere, shipped ones included" '[ "$(rd next)" = R4 ]'
check "roadmap path: the existing file, from a subfolder; docs/ is found; else where to put it" '[ "$(cd src && rd path)" = "$P/ROADMAP.md" ] && [ "$(rd path "$box/solo")" = "$box/solo/ROADMAP.md" ]'
road "$(ago 60)" "$(ago 90)" "$(ago 200)" > ROADMAP.md; out=$(rd check); rc=$?
check "roadmap: not reviewed, stuck in Now, and forgotten in Later -> WARN each, exit 0" '[ $rc -eq 0 ] && has "last reviewed 60 days ago" && has "in Now for 90 days" && has "in Later for 200 days"'
{ echo '# Roadmap'; echo '## Now'; for i in 1 2 3 4; do echo "### R$i — p$i"; echo '- why: x'; echo '- done when: y'; echo "- since: $(ago 1)"; done; echo '### R1 — again'; echo '- why:'; echo '### No id here'; echo '## Next'; echo '### R9 — n'; echo '## Later'; echo '- R8 · no date'; } > ROADMAP.md
out=$(rd check); rc=$?
check "roadmap: too much in Now, a double id, no id, missing fields and no review date -> FAIL" '[ $rc -ne 0 ] && has "6 items in Now; 3 at most" && has "used twice: R1" && has "no R-number on: No id here" && has "in Now without: why done-when since" && has "in Next without: why" && has "no \"Reviewed:"'
check "roadmap: HO_ROADMAP_NOW raises the limit" '! HO_ROADMAP_NOW=6 rd check | grep -qF "items in Now;"'
printf '# Plans\n\n## Ideas\n- x\n' > ROADMAP.md; out=$(rd check); rc=$?
check "roadmap: another shape is somebody's work: one WARN, exit 0" '[ $rc -eq 0 ] && has roadmap:format && has "0 fail, 1 warn"'
out=$(up check); check "check: roadmap findings appear in upkeep" 'has "WARN roadmap:format"'

# --- the commands say what the scripts do ------------------------------------------------------
U="$REPO/commands/upkeep.md"; R="$REPO/commands/roadmap.md"
check "/upkeep: runs the installed script, archives, and keeps public steps with the user" 'grep -qF "hooks/harnessoperator/upkeep.sh" "$U" && grep -qF "Archive, never delete" "$U" && grep -qF "are the user'"'"'s. Prepare them, then ask" "$U"'
check "/upkeep: the profile example is valid JSON with a known status" 'sed -n "/^\`\`\`json/,/^\`\`\`/p" "$U" | sed "1d;\$d" | jq -e ".status == \"active\" and (.facts | length == 2)" >/dev/null'
mkdir "$box/ex"; sed -n '/^# Roadmap$/,/^```/p' "$R" | sed '$d' > "$box/ex/ROADMAP.md"
check "/roadmap: its own example has no FAIL" 'rd check "$box/ex" | grep -qF "roadmap: 0 fail"'

echo; echo "passed $pass, failed $fail"
[ $fail -eq 0 ]
