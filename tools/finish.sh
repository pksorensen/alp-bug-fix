#!/usr/bin/env bash
# Station «Afslut»: et kodetrin (`trigger.run`), ingen LLM. Kortet er her fordi et
# menneske godkendte porten «PR godkendt». Scriptet finder DETTE korts bugfix-PR i
# projektets repo og afgør kortet på GitHubs tilstand — ikke på et jobs status:
#
#   merget allerede                      → exit 0  (Rettet)
#   åbent, ingen røde checks, mergebart  → squash-merge, læs tilstanden igen,
#                                          exit 0 kun hvis GitHub siger MERGED
#   lukket uden merge, konflikt, røde
#   checks, ændringer ønsket, udkast     → exit 1  (Stoppet)
#   kunne ikke afgøres                   → exit 2  (Stoppet)
#
# Der kan være flere bugfix-PR'er åbne på én gang, ét pr. kort. Derfor findes PR'et på
# kortets id, ikke på «det nyeste med præfikset»:
#
#   - grenen er præcis `alp/bug-<de første 8 tegn af kort-id'et>` (sat af «Ret»),
#   - grenen ligger i projektets eget repo (ikke en fork),
#   - beskrivelsen bærer præcis `<!-- alp-bug-fix kort:<hele kort-id'et> -->`.
#
# Kort-id'et kommer fra AGENTICS_TASK_ID, som runneren eksporterer til kodetrin fra
# pks 7.52.0 (pks-cli AgenticsRunnerRunCommand.CodeStep.cs, BuildCodeStepIdentityExportLines).
# Mangler den, stopper scriptet — det gætter aldrig.
#
# DRY_RUN=1 gør alt undtagen selve `gh pr merge` — til at prøve scriptet mod et repo.
#
# Runneren sender kun en `exit N`-linje og de SIDSTE ~2000 tegn af outputtet til kortet
# (pks-cli CodeStepLogsMaxChars), så resuméet og linjen `UDFALD: …` skrives TIL SIDST.
set -uo pipefail

BRANCH_PREFIX="${BRANCH_PREFIX:-alp/bug-}"
WAIT_MINUTES="${WAIT_MINUTES:-20}"
DRY_RUN="${DRY_RUN:-0}"

out() { echo "$*"; }
fail_setup() { out "UDFALD: fejl — $*"; exit 2; }

CARD="${AGENTICS_TASK_ID:-}"
[ -n "$CARD" ] || fail_setup "runneren gav ikke kortets id (AGENTICS_TASK_ID mangler — kræver pks ≥ 7.52.0 på runneren). Opdatér runneren og kør «Afslut» igen, eller merg PR'et på GitHub og flyt kortet."
# Runneren afviser selv id'er med andre tegn; tjekket her holder også hvis den ikke gør.
[[ "$CARD" =~ ^[A-Za-z0-9_-][A-Za-z0-9._-]{0,199}$ ]] || fail_setup "AGENTICS_TASK_ID har en form linjen ikke kender"
BRANCH="${BRANCH_PREFIX}${CARD:0:8}"
MARKER="<!-- alp-bug-fix kort:${CARD} -->"

# shellcheck source=gh-env.sh
source "$(dirname "${BASH_SOURCE[0]}")/gh-env.sh" || fail_setup "gh kunne ikke sættes op"
command -v jq >/dev/null 2>&1 || fail_setup "jq mangler i devcontaineren"

REPO="$(gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null)" \
  || fail_setup "kunne ikke slå projektets repo op med gh (står stationen i en checkout med origin på GitHub?)"
[ -n "$REPO" ] || fail_setup "kunne ikke slå projektets repo op"
out "Repo: $REPO"
out "Kort: $CARD"
out "Gren: $BRANCH"

FIELDS="number,url,title,state,headRefName,headRefOid,isCrossRepository,body,createdAt,isDraft,mergeable,mergeStateStatus,reviewDecision"
VIEW_FIELDS="$FIELDS,statusCheckRollup"

# PR'er fra præcis kortets gren i projektets EGET repo. Et fork-PR kan bære et hvilket
# som helst grennavn og en hvilken som helst beskrivelse, så det tæller aldrig.
on_branch() {
  jq --arg b "$BRANCH" '[.[] | select(.headRefName == $b and .isCrossRepository == false)]'
}

# `--head` filtrerer på grennavnet; jq-filteret ovenfor holder også hvis gh's filter
# skulle være løsere. Giver det ingenting, de seneste 200 som reserve.
raw="$(gh pr list --repo "$REPO" --state all --head "$BRANCH" --limit 50 --json "$FIELDS" 2>/dev/null)" \
  || fail_setup "gh pr list fejlede"
prs="$(on_branch <<<"$raw")"
if [ "$(jq 'length' <<<"$prs")" -eq 0 ]; then
  raw="$(gh pr list --repo "$REPO" --state all --limit 200 --json "$FIELDS" 2>/dev/null)" \
    || fail_setup "gh pr list fejlede"
  prs="$(on_branch <<<"$raw")"
fi

# Et ÅBENT PR fra kortets gren uden præcis dette korts markør: «Ret» glemte markøren,
# eller et andet kort har samme 8 første tegn (id'ets første 8 tegn er et tidsstempel i
# millisekunder). Begge dele afgør et menneske — linjen merger ikke noget den ikke kan
# knytte til kortet.
foreign_open="$(jq -r --arg m "$MARKER" '[.[] | select(.state == "OPEN"
    and (((.body // "") | contains($m)) | not))] | map(.url) | join(" ")' <<<"$prs")"
if [ -n "$foreign_open" ]; then
  out "UDFALD: fejl — åbent PR fra $BRANCH uden dette korts markør: $foreign_open. Merg eller luk det på GitHub, og flyt kortet."
  exit 2
fi

ours="$(jq --arg m "$MARKER" '[.[] | select((.body // "") | contains($m))]' <<<"$prs")"
open_count="$(jq '[.[] | select(.state == "OPEN")] | length' <<<"$ours")"
if [ "$open_count" -gt 1 ]; then
  jq -r '.[] | select(.state == "OPEN") | "  - #\(.number) \(.url)"' <<<"$ours"
  out "UDFALD: fejl — $open_count åbne PR'er for kortet; linjen ved ikke hvilket der er godkendt. Luk de forkerte på GitHub og kør «Afslut» igen."
  exit 2
fi
# Åbent før merget før lukket; inden for hver tilstand det nyeste.
pr="$(jq '[.[] | . + {rank: ({"OPEN": 0, "MERGED": 1, "CLOSED": 2}[.state] // 3)}]
          | sort_by(.rank, (.createdAt | fromdateiso8601 | -.)) | .[0] // empty | del(.rank)' <<<"$ours")"
[ -n "$pr" ] || { out "UDFALD: fejl — intet PR fra $BRANCH med kortets markør i $REPO"; exit 2; }

num="$(jq -r .number <<<"$pr")"
url="$(jq -r .url <<<"$pr")"
out "PR: #$num $(jq -r .title <<<"$pr")"

view() { gh pr view "$num" --repo "$REPO" --json "$VIEW_FIELDS" 2>/dev/null; }

case "$(jq -r .state <<<"$pr")" in
  MERGED) out "UDFALD: merget — allerede merget på GitHub · $url"; exit 0 ;;
  CLOSED) out "UDFALD: lukket — PR'et blev lukket uden merge · $url"; exit 1 ;;
esac

[ "$(jq -r .isDraft <<<"$pr")" = "true" ] && { out "UDFALD: udkast — PR'et er markeret som udkast; linjen merger ikke et udkast · $url"; exit 1; }
[ "$(jq -r .reviewDecision <<<"$pr")" = "CHANGES_REQUESTED" ] && { out "UDFALD: ændringer ønsket — en reviewer har bedt om ændringer på GitHub · $url"; exit 1; }

# Vent på checks der stadig kører, og på at GitHub har regnet mergebarheden ud.
deadline=$(( $(date +%s) + WAIT_MINUTES * 60 ))
while :; do
  pr="$(view)" || fail_setup "gh pr view #$num fejlede"
  # Er grenen eller beskrivelsen ændret siden opslaget, er det ikke længere kortets PR.
  if ! jq -e --arg b "$BRANCH" --arg m "$MARKER" \
      '.headRefName == $b and .isCrossRepository == false and ((.body // "") | contains($m))' <<<"$pr" >/dev/null; then
    out "UDFALD: fejl — PR #$num har ikke længere kortets gren eller markør · $url"; exit 2
  fi
  state="$(jq -r .state <<<"$pr")"
  case "$state" in
    MERGED) out "UDFALD: merget — merget på GitHub undervejs · $url"; exit 0 ;;
    CLOSED) out "UDFALD: lukket — PR'et blev lukket uden merge · $url"; exit 1 ;;
  esac
  # En kladde undervejs er et menneskes «vent»: stop i stedet for at merge den.
  [ "$(jq -r .isDraft <<<"$pr")" = "true" ] && { out "UDFALD: udkast — PR'et blev sat som udkast undervejs; linjen merger ikke · $url"; exit 1; }
  mergeable="$(jq -r .mergeable <<<"$pr")"
  [ "$mergeable" = "CONFLICTING" ] && { out "UDFALD: konflikt — PR'et kan ikke merges uden at løse konflikter · $url"; exit 1; }

  # Checks læses fra statusCheckRollup på samme opslag: en fejl der giver tomt svar må
  # ikke kunne læses som «ingen checks». Et element er enten en CheckRun
  # (status/conclusion) eller en StatusContext (state).
  red="$(jq -r '[.statusCheckRollup[]? | select(
            (.conclusion // "" | IN("FAILURE","CANCELLED","TIMED_OUT","ACTION_REQUIRED","STARTUP_FAILURE"))
            or (.state // "" | IN("FAILURE","ERROR")))
          | (.name // .context // "?")] | join(", ")' <<<"$pr")"
  [ -n "$red" ] && { out "UDFALD: røde checks — $red · $url"; exit 1; }
  pending="$(jq '[.statusCheckRollup[]? | select(
            (has("status") and .status != "COMPLETED")
            or (.state // "" | IN("PENDING","EXPECTED")))] | length' <<<"$pr")"

  if [ "$pending" -eq 0 ] && [ "$mergeable" = "MERGEABLE" ]; then
    break
  fi
  if [ "$(date +%s)" -ge "$deadline" ]; then
    out "UDFALD: ventetid udløbet — efter $WAIT_MINUTES min: $pending check(s) kører stadig, mergeable=$mergeable · $url"
    exit 1
  fi
  out "venter: $pending check(s) kører, mergeable=$mergeable …"
  sleep 30
done

out ""
out ">>> Merger #$num «$(jq -r .title <<<"$pr")» fra $(jq -r .headRefName <<<"$pr") @ $(jq -r '.headRefOid[0:12]' <<<"$pr")"
if [ "$DRY_RUN" = "1" ]; then
  out "UDFALD: tørløb — ville squash-merge nu · $url"
  exit 0
fi
# --repo gør at gh ikke rører den lokale checkout (ingen skift af gren).
# --match-head-commit: GitHub merger kun hvis grenen stadig står på den commit hvis
# checks lige blev læst. Er der pushet noget nyt imens, afviser GitHub — hellere
# «Stoppet» end at merge noget ingen har set checks for.
head_sha="$(jq -r .headRefOid <<<"$pr")"
[ -n "$head_sha" ] && [ "$head_sha" != "null" ] || fail_setup "kunne ikke læse PR'ets head-commit"
merge_err="$(gh pr merge "$num" --repo "$REPO" --squash --delete-branch --match-head-commit "$head_sha" 2>&1 >/dev/null)"
merge_rc=$?

# Beviset er GitHubs tilstand bagefter, ikke exit-koden fra merge-kaldet.
pr="$(view)" || fail_setup "gh pr view #$num fejlede efter merge"
if [ "$(jq -r .state <<<"$pr")" = "MERGED" ]; then
  out "UDFALD: merget — squash-merget af linjen · $url"
  exit 0
fi
echo "$merge_err" | tail -3
out "UDFALD: ikke merget — gh pr merge gav exit $merge_rc, mergeStateStatus=$(jq -r .mergeStateStatus <<<"$pr") (fx krævet review eller branch protection) · $url"
exit 1
