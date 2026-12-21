#!/usr/bin/env bash
# harnessoperator-skills — router: the mechanical half of /router (Agentic Knowledge Routers).
#
# A knowledge source too big to read (hundreds of skills, effects, policies, past projects)
# gets one card per item: what it is, when to use it, when it only looks right, and the
# words people really use to ask for it. An agent never reads the source to choose. It asks
# this script for the few cards that fit a need, chooses among them by their use_when and
# not_when lines, and opens only the item it chose. The cards are written once and read on
# every question, so most of this script is `check`: it refuses a card that is vague, that
# is missing a field, or whose own example asks lead to a different card.
#
# Cards alone are not enough. People ask in situations ("fewer cancellations"), cards answer
# in subjects ("peak-end rule"), and the two rarely share a word. So a router also has a
# short list of situations (routes.jsonl): each names the cards that serve it, best first,
# and the cards never to use there. It is short enough for an agent to read whole and pick
# from by meaning; the words on each route only let `find` guess when nobody picked.
#
# A router is a folder: router.json (what the source holds, when to consult it),
# cards.jsonl (one card per line), routes.jsonl (one situation per line) and evals.jsonl
# (needs with the cards they must find). Routers live in ~/.claude/routers/<name>/ and in
# <project>/.claude/routers/<name>/.
#
# Usage:
#   router.sh list                        every router: what it holds, when to consult it
#   router.sh routes <router>             the situations this router knows, one line each
#   router.sh find <router> "<need>" [--route id,id] [-n N]
#                                         the N cards that fit, best first; --route names the
#                                         situations you chose instead of letting it guess
#   router.sh browse <router> [shelf]     the shelves, or one shelf's cards, one line each
#   router.sh show <router> <id>          one whole card
#   router.sh check <router>              refuse weak cards and routes (exit 1 on any FAIL)
#   router.sh eval <router>               run evals.jsonl (exit 1 on any FAIL)
#   router.sh eval <router> --holdout     run holdout.jsonl: needs never fixed against, so
#                                         the honest number; reports only, never fails
# <router> is a name or a path to the folder. Same input, same output: no model, no network.
# Needs bash and jq. Tests: bash tests/test-checkpoint.sh

# The shortlist an agent reads. `find`, `eval` and the ask test in `check` all use this one
# number and the same scoring (pick), so an ask that passes `check` is one `find` shows
# its card for when no situation is chosen.
TOP=${HO_ROUTER_TOP:-5}
ROOT=${HO_ROUTERS_DIR:-$HOME/.claude/routers}

die() { echo "router.sh: $*" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || die "jq is not installed"

# Every folder that can hold routers: the project's (from here or the repo root) first,
# so a project can carry a router of its own knowledge, then the user's.
router_dirs() {
  local top; top=$(git rev-parse --show-toplevel 2>/dev/null)
  { echo "$PWD/.claude/routers"; [ -n "$top" ] && echo "$top/.claude/routers"; echo "$ROOT"; } | awk '!seen[$0]++'
}

resolve() {
  [ -n "$1" ] || die "which router? Run: router.sh list"
  if [ -f "$1/cards.jsonl" ]; then (cd "$1" && pwd); return; fi
  local d
  while IFS= read -r d; do
    [ -f "$d/$1/cards.jsonl" ] && { echo "$d/$1"; return; }
  done <<EOF
$(router_dirs)
EOF
  die "no router named '$1' (looked in: $(router_dirs | tr '\n' ' ')). Run: router.sh list"
}

# Loaded by every command that scores: the cards, a word index over them, and the scoring.
# - A word counts once per card, at the weight of the strongest field it appears in: the name
#   and the asks (how people phrase it) weigh 3, what and use_when 2, gives and shelf 1.
# - not_when is deliberately not indexed: it describes needs the card must NOT attract.
# - Rare words weigh more than common ones (the BM25 form of inverse document frequency).
# - stem is crude on purpose: it only has to make "checkpoints" meet "checkpoint".
STOP='a an the of and or vs in on at to for with by from our my your we i it its is are be as that this so but not no do does how what when which who can should would will me us you they them their there here have has had was were been than then into about over under up out if any all some more most'
PRELUDE='
($stop|split(" ")|map({key:.,value:1})|from_entries) as $S
| def stem: . as $w | (first(("ing","ed","es","s","e") as $s
      | select(($w|endswith($s)) and (($w|length)-($s|length) >= 3)) | $w[:($w|length)-($s|length)]) // $w);
  def toks: ascii_downcase | [scan("[a-z0-9]+")] | map(select(length > 1 and ($S[.]|not)) | stem);
  def nw: if type=="object" then (.when // "" | tostring) + (if .instead then " (instead: \(.instead))" else "" end) else tostring end;
  def bag($skip): reduce (
        ((.name // "") | tostring | toks[] | [., 3]),
        ((.asks // []) | to_entries[] | select(.key != $skip) | .value | tostring | toks[] | [., 3]),
        ((.use_when // [])[] | tostring | toks[] | [., 2]),
        ((.what // "") | tostring | toks[] | [., 2]),
        ((.gives // "") | tostring | toks[] | [., 1]),
        ((.shelf // "") | tostring | toks[] | [., 1])
      ) as [$t, $w] ({}; if (.[$t] // 0) < $w then .[$t] = $w else . end);
  ($cards|length) as $N
| ($cards|map(bag(-1))) as $bags
| (reduce ($bags|to_entries[]) as $e ({};
      reduce ($e.value|to_entries[]) as $p (.; .[$p.key] += [[$e.key, $p.value]]))) as $post
| ($post|map_values(length as $df | (1 + ($N - $df + 0.5) / ($df + 0.5)) | log)) as $idf
| ($cards|to_entries|map({key: (.value.id|tostring), value: .key})|from_entries) as $at
| def qtoks: toks | unique;
  def ranked($qt): reduce $qt[] as $t ({};
        reduce (($post[$t] // [])[]) as [$i, $w] (.; .[$i|tostring] += $w * $idf[$t]))
      | to_entries | map({i: (.key|tonumber), s: .value}) | sort_by([-.s, .i]);
  def rx: gsub("(?<c>[.^$*+?()\\[\\]{}|\\\\])"; "\\\(.c)");
  # A route fires when one of its words starts a word of the need ("cancel" meets
  # "cancellation"). pattern is the escape hatch: a regular expression used as it is.
  def fires($need): (.pattern // ((.words // []) | map(rx) | join("|"))) as $p
      | ($p|length) > 0 and ($need | test("(^|[^a-z0-9])(" + $p + ")"; "i"));
  # The score of a card is two parts on the same 0..1 scale, so neither can drown the other:
  # - words: how well the need matches the card, as a share of the best match;
  # - situation: the routes that fired, or that the caller chose, each put their cards
  #   forward. Being listed is most of it (the last card of a route still gets half of what
  #   the first gets), so the words of the need rank the cards inside a situation.
  # A situation the caller chose counts for more than the words; one the script guessed
  # from a word counts for less, because a guess can be wrong and must not bury a card the
  # need plainly names. The same reasoning for never: a chosen route removes its never
  # cards; a guessed one leaves them where they are, and find warns on the card.
  # The closest card by words always keeps the last place of the shortlist: a situation with
  # many cards, or two situations, would otherwise fill every place and hide a card the
  # need names outright.
  # $own replaces the word score of one card: check uses it to take an ask out of its own card.
  def pick($need; $forced; $own):
      (($forced|length) > 0) as $chosen
    | ($routes | map(select(.id as $id | if $chosen then ($forced|index($id)) else fires($need) end))) as $fired
    | ($fired | map((.never // [])[]) | unique) as $never
    | (ranked($need|qtoks) | if $own then (map(select(.i != $own.i)) + (if $own.s > 0 then [$own] else [] end) | sort_by([-.s, .i])) else . end) as $lex
    | (($lex[0].s // 0) | if . > 0 then . else 1 end) as $max
    | (reduce $lex[] as $l ({}; .[$l.i|tostring] = $l.s / $max)) as $base
    | (reduce ($fired[] | (.weight // 1) as $w | (.cards // []) as $c | ($c|length) as $len | $c | to_entries[] | select($at[.value] != null)
              | [($at[.value]|tostring), $w * (1 - 0.5 * .key / $len)]) as [$i, $v] ({}; .[$i] += $v)) as $vote
    | ([$vote[]] | max // 1) as $vmax
    | (if $chosen then $rc else $rg end) as $R
    | (reduce ($vote|to_entries[]) as $e ($base; .[$e.key] += $R * $e.value / $vmax)) as $score
    # A never card the need itself points at (it is among the closest by words) is what the
    # person is asking about, so it is reported apart: the answer is "do not use it, and why".
    | {fired: ($fired|map(.id)), $never, $chosen,
       named: ($lex[:5] | map($cards[.i].id) | map(select(. as $id | $never|index($id)))),
       picks: ($score | to_entries | map({i: (.key|tonumber), s: .value})
               | map(select(($chosen and ($cards[.i].id as $id | $never|index($id))) | not)) | sort_by([-.s, .i])
               | ($lex[0] // {s: 0}) as $b
               | if ($fired|length) > 0 and $top > 1 and $b.s > 0 and any(.[]; .i == $b.i) and (.[:$top] | any(.i == $b.i) | not)
                 then .[:$top - 1] + map(select(.i == $b.i)) + (.[$top - 1:] | map(select(.i != $b.i))) else . end)};
  def pick($need; $forced): pick($need; $forced; null);
'
# How much a situation counts against a full word match (1.0): chosen by the caller, or
# guessed from the words of the need. Defaults, not tuned values: on the sets tried, results
# on unseen needs barely moved across a wide range of both.
# WEAK: when no situation fired and the closest card covers less than this share of the need,
# find says the match is weak.
RC=${HO_ROUTER_RC:-1.5}; RG=${HO_ROUTER_RG:-0.75}; WEAK=${HO_ROUTER_WEAK:-0.34}
jqs() { jq --arg stop "$STOP" --argjson rc "$RC" --argjson rg "$RG" "$@"; }

load() {   # sets dir, name, routes; stops on a file jq cannot parse, naming the line
  dir=$(resolve "$1") || exit 1
  name=$(basename "$dir")
  local err
  err=$(jq -c . "$dir/cards.jsonl" 2>&1 >/dev/null) || die "$dir/cards.jsonl is not one JSON object per line: $err"
  [ -s "$dir/cards.jsonl" ] || die "$dir/cards.jsonl is empty"
  # No routes file is a valid router (word overlap only): every command reads an empty list then.
  routes=/dev/null
  if [ -f "$dir/routes.jsonl" ]; then
    routes="$dir/routes.jsonl"
    err=$(jq -c . "$routes" 2>&1 >/dev/null) || die "$routes is not one JSON object per line: $err"
    err=$(jq -r 'select(.pattern) | . as $r | try ("" | test($r.pattern; "i") | empty) catch ($r.id|tostring)' "$routes" | tr '\n' ' ')
    [ -z "$err" ] || die "$routes: the pattern of these situations is not a valid regular expression: $err"
  fi
}

cmd=${1:-}; [ $# -gt 0 ] && shift
case "$cmd" in

list)
  found=0
  while IFS= read -r d; do
    for r in "$d"/*/; do
      [ -f "${r}cards.jsonl" ] || continue
      found=1
      jq -rn --arg n "$(basename "$r")" --arg c "$(grep -c . "${r}cards.jsonl")" --slurpfile r "${r}router.json" '
        ($r[0] // {}) as $r
        | "\($n) (\($c) cards): \($r.holds // "router.json has no \"holds\" line")"
          + (if ($r.consult_when // [] | length) > 0 then "\n  consult when: " + ($r.consult_when | join("; ")) else "" end)
          + (if ($r.not_for // [] | length) > 0 then "\n  not for: " + ($r.not_for | join("; ")) else "" end)' 2>/dev/null ||
        echo "$(basename "$r"): router.json is missing or not JSON ($r)"
    done
  done <<EOF
$(router_dirs)
EOF
  [ $found = 1 ] || echo "No routers yet (looked in: $(router_dirs | tr '\n' ' ')). Build one with /router build <source>."
  ;;

routes)
  load "$1"
  [ -s "$routes" ] || { echo "$name has no routes.jsonl: find works on word overlap alone. Add situations when needs and cards do not share words."; exit 0; }
  jq -r '"\(.id)\t\(.label // "")" + (if .when then ": \(.when)" else "" end) + "  (\(.cards // [] | length) cards)"' "$routes"
  echo; echo "Pick the one to three situations that match the need, then: router.sh find $name \"<need>\" --route id,id"
  ;;

find)
  load "$1"; shift; need=; forced=
  while [ $# -gt 0 ]; do
    case "$1" in
      --route) forced=${2:-}; shift ;;
      -n) TOP=${2:-$TOP}; shift ;;
      --*) die "find does not know the option $1 (it takes --route id,id and -n N)" ;;
      *) need="$need${need:+ }$1" ;;
    esac
    shift
  done
  [ -n "$need$forced" ] || die 'usage: router.sh find <router> "<need>" [--route id,id] [-n N]'
  out=$(jqs -rn --arg need "$need" --arg forced "$forced" --arg rname "$name" --argjson top "$TOP" --argjson weak "$WEAK" \
      --slurpfile cards "$dir/cards.jsonl" --slurpfile routes "$routes" "$PRELUDE"'
    ($need|qtoks) as $qt
    | ($forced|split(",")|map(gsub("^\\s+|\\s+$"; ""))|map(select(length > 0))) as $f
    | ($f|map(select(. as $id | $routes|any(.id == $id)|not))) as $ghost
    | pick($need; $f) as $p
    | $p.picks as $r
    | ranked($qt)[0] as $b
    | ([$qt[] | ($idf[.] // ((1 + ($N + 0.5) / 0.5) | log))] | add // 0) as $all
    | ([$qt[] | select(. as $t | $b != null and (($post[$t] // []) | any(.[0] == $b.i))) | $idf[.]] | add // 0) as $hit
    | if ($ghost|length) > 0 then
        "No situation named \($ghost|join(", ")) in \($rname). See: router.sh routes \($rname)"
      elif ($r|length) == 0 then
        "No card in \($rname) fits: \($need)",
        "Read the situations (router.sh routes \($rname)) and pass --route, or browse the shelves (router.sh browse \($rname)).",
        "If nothing there fits either, this source does not hold it: say so, do not force a card."
      else
        "# \($rname): \([$top, ($r|length)]|min) of \($N) cards for: \($need)",
        (if ($p.fired|length) > 0 then "Situations: \($p.fired|join(", "))"
         elif ($routes|length) > 0 then "No situation recognised, word overlap only: read router.sh routes \($rname) and run again with --route"
         else empty end),
        # Only when no situation fired: a need phrased as a situation shares few words with its
        # card by design, and the situation that fired is the evidence the source holds it.
        (if ($p.fired|length) == 0 and $all > 0 and ($hit / $all) < $weak then
           "Weak match: the closest card covers \($hit / $all * 100 | floor)% of what the need says. This source may not hold it: if no card below fits by its use when line, say so."
         else empty end),
        ($r[:$top] | to_entries[] | .key as $k | .value.i as $i | $cards[$i] as $c
          | "",
            "\($k + 1). \($c.id) — \($c.name)" + (if $c.shelf then "  [\($c.shelf)]" else "" end),
            "   what: \($c.what)",
            "   use when: \($c.use_when // [] | map(tostring) | join("; "))",
            "   not when: \($c.not_when // [] | map(nw) | join("; "))",
            (if $c.gives then "   gives: \($c.gives)" else empty end),
            (if $c.caveat then "   caveat: \($c.caveat)" else empty end),
            "   open: \($c.open)",
            (if ($p.chosen|not) and ($p.never|index($c.id)) then "   warning: a guessed situation lists this card under never. If that situation is what the user means, do not use this card" else empty end)),
        (def nv: map(. as $id | ($cards[$at[$id] // -1] // {}) | $id + (if .caveat then " (\(.caveat))" else "" end)) | join("; ");
         (if $p.chosen then
            (if ($p.named|length) > 0 then "", "The need points at a card that must not be used here. Say so, with its caveat: \($p.named|nv)" else empty end),
            (($p.never - $p.named) | if length > 0 then "", "Also wrong for these situations: \(nv)" else empty end)
          elif ($p.never|length) > 0 then "", "Wrong for the guessed situations, if they are what the user means: \($p.never|nv)"
          else empty end)),
        "",
        "Choose by use when / not when, not by rank. Open only the cards you choose. If none fits, say so."
      end') || die "find could not run on $dir"
  printf '%s\n' "$out"
  case "$out" in "No situation named"*) exit 1 ;; esac
  ;;

browse)
  load "$1"
  jq -rn --arg shelf "${2:-}" --arg rname "$name" --slurpfile cards "$dir/cards.jsonl" '
    if $shelf == "" and ($cards|any(.shelf)) then
      ($cards | group_by(.shelf // "(no shelf)")[] | "\(.[0].shelf // "(no shelf)") (\(length))"),
      "", "One shelf: router.sh browse \($rname) \"<shelf>\""
    else
      ($cards[] | select($shelf == "" or .shelf == $shelf) | "\(.id) — \(.what)")
    end'
  ;;

show)
  load "$1"; [ -n "${2:-}" ] || die "usage: router.sh show <router> <id>"
  jq -e --arg id "$2" 'select(.id == $id)' "$dir/cards.jsonl" || die "no card '$2' in $name"
  ;;

check)
  load "$1"
  { [ -f "$dir/router.json" ] && jq -e . "$dir/router.json" >/dev/null 2>&1; } || { echo "FAIL router.json is missing or not JSON: it must say what the source holds and when to consult it"; echo "check $name: 1 FAIL"; exit 1; }
  nevals=0; nrouted=0; nhold=0
  [ -f "$dir/evals.jsonl" ] && nevals=$(grep -c . "$dir/evals.jsonl") && nrouted=$(jq -c 'select((.routes // [])|length > 0)' "$dir/evals.jsonl" 2>/dev/null | grep -c .)
  [ -f "$dir/holdout.jsonl" ] && nhold=$(grep -c . "$dir/holdout.jsonl")
  out=$(jqs -rn --argjson top "$TOP" --argjson nevals "$nevals" --argjson nrouted "$nrouted" --argjson nhold "$nhold" --arg rname "$name" --slurpfile router "$dir/router.json" \
      --slurpfile cards "$dir/cards.jsonl" --slurpfile routes "$routes" "$PRELUDE"'
    # Words that describe nothing: a card using them can be about anything.
    def vague: "\\b(various|etc|and more|and so on|helps? with|useful|stuff|things|comprehensive|powerful|versatile|general[- ]purpose|many (tasks|uses))\\b";
    def str: type == "string" and length > 0;
    ($router[0]) as $R
    | ($cards|map(.id)|map(select(type=="string"))|map({key:.,value:1})|from_entries) as $known
    | (if ($R.holds|str|not) then "FAIL router.json: no \"holds\" (one sentence: what this source contains)" else empty end),
      (if (($R.consult_when // [])|length) < 1 then "FAIL router.json: no \"consult_when\" (the needs that should send an agent here)" else empty end),
      (if (($R.not_for // [])|length) < 1 then "WARN router.json: no \"not_for\" (what people will wrongly bring here)" else empty end),

      ($cards|to_entries[] | .key as $i | .value as $c | "\($c.id // "card on line \($i + 1)")" as $L
        | (if ($c.id|str|not) or ($c.id|test("^[a-z0-9][a-z0-9-]*$")|not) then "FAIL \($L): id must be kebab-case" else empty end),
          (if ($c.name|str|not) then "FAIL \($L): no name" else empty end),
          (if ($c.what|str|not) then "FAIL \($L): no what"
           elif ($c.what|length) < 40 then "FAIL \($L): what is \($c.what|length) characters; say what it is and what it produces in one full sentence (40-300)"
           elif ($c.what|length) > 300 then "FAIL \($L): what is \($c.what|length) characters; one sentence, the detail belongs in the item (40-300)" else empty end),
          (if (($c.use_when // [])|length) < 2 then "FAIL \($L): needs at least 2 use_when situations" else empty end),
          (if (($c.not_when // [])|length) < 1 then "FAIL \($L): needs at least 1 not_when (the need that looks right for it and is not)" else empty end),
          (if (($c.asks // [])|length) < 3 then "FAIL \($L): needs at least 3 asks, in the words a person would really type" else empty end),
          (if ($c.open|str|not) then "FAIL \($L): no open (the path or command that gives the whole item)" else empty end),
          (($c.not_when // [])[] | select(type == "object" and .instead != null) | .instead
            | select($known[.]|not) | "FAIL \($L): not_when points to \"\(.)\", which is not a card here"),
          ([$c.what, ($c.use_when // [])[]] | map(select(type == "string") | [match(vague; "gi").string]) | add // [] | select(length > 0)
            | "WARN \($L): vague words (\(map(ascii_downcase)|unique|join(", "))): name the concrete case instead")),

      ($cards|map(select(.id|str))|group_by(.id)[] | select(length > 1) | "FAIL \(.[0].id): id used by \(length) cards"),

      ([$cards[] | .id as $id | (.asks // [])[] | {a: (tostring|ascii_downcase), $id}] | group_by(.a)[] | select(length > 1)
        | "FAIL ask \"\(.[0].a)\" is on \(length) cards (\(map(.id)|join(", "))): one need, one card"),

      # The test of a description: each ask must find its own card in the shortlist, with that
      # ask itself taken out of the card, so the card is found by the rest of what it says.
      # It runs through pick, the same path find uses with no --route, so a situation whose
      # words fire on the ask and push the card out fails here too, and is named.
      ($cards|to_entries[] | .key as $i | .value as $c | ($c.asks // []) | to_entries[] | .key as $k | (.value|tostring) as $ask
        | ($ask|qtoks) as $qt
        | ($c|bag($k)) as $b
        | (reduce $qt[] as $t (0; . + ($b[$t] // 0) * ($idf[$t] // 0))) as $own
        | if $own == 0 then
            "FAIL \($c.id): ask \"\($ask)\" shares no word with the rest of its card: the card does not yet speak the language of the person asking"
          else
            pick($ask; []; {i: $i, s: $own}) as $p
            | ($p.picks | map(.i) | index($i)) as $place
            | if $place < $top then empty
              else "FAIL \($c.id): ask \"\($ask)\" finds \($p.picks[:3]|map($cards[.i].id)|join(", ")) first (own place \($place + 1))"
                 + (if ($p.fired|length) > 0 then ", after the situations \($p.fired|join(", ")) fired on it: list this card there or narrow their words; or" else ":" end)
                 + " say what sets this card apart, or the ask belongs to the other card"
              end
          end),

      # A situation whose words fire on a large share of everything people ask is a guess that
      # is wrong most of the time. With few routes a large share is normal, hence the 3/routes.
      ([$cards[] | (.asks // [])[] | tostring]) as $asks
      | ($routes[] | select(.id|str) | . as $r | ([$asks[] | select(. as $a | $r | fires($a))] | length) as $n
          | select(($asks|length) >= 10 and ($n / ($asks|length)) > ([0.15, 3 / ($routes|length)]|max))
          | "WARN route \($r.id): its words fire on \($n) of \($asks|length) asks: use phrases only this situation would contain, or drop the words so only --route uses it"),

      # shortcut: every pair is compared, so this is skipped above 600 cards; split the source into routers first.
      (if $N <= 600 then
         ($cards|map((.what // "")|tostring|toks|unique)) as $w
         | range(0; $N) as $i | range($i + 1; $N) as $j
         | (($w[$i] - ($w[$i] - $w[$j]))|length) as $both
         | select($both > 0 and ($both / (($w[$i] + $w[$j])|unique|length)) >= 0.6)
         | "WARN \($cards[$i].id) and \($cards[$j].id): their what lines say nearly the same; an agent cannot choose between them"
       else "WARN \($N) cards: near-duplicate descriptions were not compared (over 600)" end),

      ($routes[] | . as $r | "route \($r.id // "with no id")" as $L
        | (if ($r.id|str|not) then "FAIL \($L): no id" else empty end),
          (if ($r.label|str|not) then "FAIL \($L): no label (the situation, in the words of the person asking)" else empty end),
          (if (($r.cards // [])|length) < 1 then "FAIL \($L): lists no cards" else empty end),
          (if (($r.cards // [])|length) > $top then "WARN \($L): lists \($r.cards|length) cards, more than the shortlist of \($top): a need that shares no word with them sees only the first \($top); split the situation" else empty end),
          (if (($r.words // [])|length) < 1 and ($r.pattern|str|not) then "WARN \($L): no words, so find only uses it when --route names it" else empty end),
          ([($r.cards // [])[], ($r.never // [])[]] | map(select($known[.]|not)) | select(length > 0)
            | "FAIL \($L): names cards that do not exist: \(join(", "))"),
          ((($r.cards // []) - (($r.cards // []) - ($r.never // []))) | select(length > 0)
            | "FAIL \($L): \(join(", ")) is under both cards and never")),
      (if ($routes|length) > 0 then
         ($routes|map((.cards // [])[], (.never // [])[])|unique) as $routed
         | (($cards|map(.id)|map(select(type == "string"))) - $routed) | select(length > 0)
         | "WARN \(length) cards are in no situation, so only word overlap finds them: \(.[:8]|join(", "))\(if length > 8 then ", ..." else "" end)"
       elif $N > 40 then "WARN \($N) cards and no routes.jsonl: a need that shares no word with a card will miss; add the situations people come with"
       else empty end),
      (if ($routes|length) > 80 then "WARN \($routes|length) situations: more than an agent reads in one look; merge them or split the router" else empty end),

      (if $N > 150 and ($cards|all(.shelf|not)) then "WARN \($N) cards and no shelf: give each card a shelf so an agent can browse when find is weak" else empty end),
      (if $nevals < 10 then "WARN \($nevals) evals: write at least 10 real needs in evals.jsonl before trusting this router" else empty end),
      # An agent picks the situation and passes --route; an eval without routes only tests the guess.
      (if ($routes|length) > 0 and $nevals > 0 and $nrouted == 0 then "WARN no eval names routes: the way an agent uses this router (--route) is untested; add \"routes\": [\"id\"] to some evals" else empty end),
      # Evals get fixed against until they pass, so their pass rate says little about new needs.
      (if $nhold == 0 then "WARN no holdout.jsonl: needs you never fix the router against are the only honest measure (router.sh eval \($rname) --holdout)" else empty end)
  ') || die "check could not run on $dir"
  [ -n "$out" ] && echo "$out"
  f=$(printf '%s\n' "$out" | grep -c '^FAIL'); w=$(printf '%s\n' "$out" | grep -c '^WARN')
  echo "check $name: $(grep -c . "$dir/cards.jsonl") cards, $f FAIL, $w WARN (ask test: own card within the top $TOP)"
  [ "$f" = 0 ]
  ;;

eval)
  load "$1"
  # --holdout runs holdout.jsonl: the same format, but needs nobody fixes the router against.
  # It is a measurement, not a gate, so it never fails the command: a gate invites fixing
  # the router until it passes, and then the number means what the evals number means.
  set=evals; [ "${2:-}" = --holdout ] && set=holdout
  [ -s "$dir/$set.jsonl" ] || die "$dir/$set.jsonl is missing: one line per need, {\"need\": \"...\", \"must\": [\"id\"], \"never\": [\"id\"]}"
  jq -c . "$dir/$set.jsonl" >/dev/null 2>&1 || die "$dir/$set.jsonl is not one JSON object per line"
  out=$(jqs -rn --argjson top "$TOP" --slurpfile cards "$dir/cards.jsonl" --slurpfile routes "$routes" \
      --slurpfile evals "$dir/$set.jsonl" "$PRELUDE"'
    ($cards|map({key:(.id|tostring),value:1})|from_entries) as $known
    | $evals[] | . as $e
    # An eval may name routes, to test the table as an agent who picked them would use it.
    | (pick($e.need; ($e.routes // [])).picks[:$top]|map($cards[.i].id)) as $got
    | ([($e.must // [])[], ($e.never // [])[]] | flatten | map(select($known[.]|not))) as $ghost
    | (($e.routes // []) | map(select(. as $id | $routes | any(.id == $id) | not))) as $noroute
    # A must item that is a list passes when any one of its cards is found.
    | ([($e.must // [])[] | (if type == "array" then . else [.] end) | select(all(.[]; . as $m | $got|index($m)|not)) | join(" or ")]) as $missing
    | ([($e.never // [])[] | select(. as $m | $got|index($m))]) as $wrong
    | if ($ghost|length) > 0 then "FAIL \($e.need) — names cards that do not exist: \($ghost|join(", "))"
      elif ($noroute|length) > 0 then "FAIL \($e.need) — names situations that do not exist: \($noroute|join(", "))"
      elif ($missing|length) + ($wrong|length) > 0 then
        "FAIL \($e.need)"
        + (if ($missing|length) > 0 then " — missing: \($missing|join("; "))" else "" end)
        + (if ($wrong|length) > 0 then " — must never show: \($wrong|join(", "))" else "" end)
        + " — got: \($got|join(", "))"
      else "PASS \($e.need)" end') || die "eval could not run on $dir"
  echo "$out"
  p=$(printf '%s\n' "$out" | grep -c '^PASS'); f=$(printf '%s\n' "$out" | grep -c '^FAIL')
  if [ $set = holdout ]; then
    echo "holdout $name: $p/$((p + f)) pass (top $TOP). Do not fix the router against these needs; once you do, replace them."
    exit 0
  fi
  echo "eval $name: $p/$((p + f)) pass (top $TOP)"
  [ "$f" = 0 ]
  ;;

*)
  sed -n '/^# Usage:/,/^# <router> is/p' "$0" | sed 's/^# \{0,1\}//'
  [ -z "$cmd" ] || [ "$cmd" = help ] || [ "$cmd" = -h ] || [ "$cmd" = --help ] || exit 1
  ;;
esac
