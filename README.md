# alp-bug-fix

En Agentics-samlebåndslinje der retter én fejl ad gangen. Et kort beskriver fejlen —
titel og beskrivelse, gerne med filstier og logudsnit. Linjen finder årsagen i
projektets repo, retter den med en fokuseret test som et pull request, og parkerer ved
en port. Et menneske godkender, og linjen merger.

```
Undersøg ──success──▶ Ret ──success──▶ ⛩ PR godkendt ──▶ Opdater ⇄ Konflikt ──▶ Afslut ──success──▶ Rettet
    │                  │                                    │
    └────failure───────┴──────────failure───────────────────┴──failure──▶ Stoppet
```

**Importér:** `https://agentics.dk/import?repo=https://github.com/pksorensen/alp-bug-fix`

Linjen har ingen plan. Kort oprettes i hånden eller af en agent, ét kort pr. fejl, med
titlen `Bug: …`.

## Stationer

| Station | Type | Gør | `success` | `failure` |
|---|---|---|---|---|
| **Undersøg** | agent, ~20 min | Læser kortet, finder årsagen i repoet og skriver en diagnose: årsag med fil og linje, den planlagte rettelse, testen der beviser den, og de præcise kommandoer for det berørte område. Ændrer intet. | Diagnosen står på kortet | Ikke en fejl, årsagen ikke fundet, fejlen ligger i et submodule eller et andet repo, eller for stor til én PR |
| **Ret** | agent | Skriver en test der fejler, retter fejlen så den består, kører den fokuserede test og typecheck for de berørte filer, pusher grenen og åbner et PR med titlen `fix: …`. | Et åbent PR med kortets markør findes på GitHub | Grenen findes, diagnosen holder ikke, rødt før eller efter, fejlen kan ikke bevises eller testes |
| ⛩ **PR godkendt** | port | Et menneske læser PR'et. | — | — |
| **Opdater** | kodetrin | Bringer kortets PR på højde med standardgrenen. | Opdateret, eller noget «Afslut» skal afgøre | Ægte konflikt med standardgrenen |
| **Konflikt** | agent | Merger standardgrenen ind i det samme PR og løser konflikten, så begge sider virker. Ændrer ikke rettelsen, så der er ingen ny port. Højst to runder. | Konflikten er løst og pushet → «Opdater» | Kræver en beslutning, rødt efter merge, tredje runde |
| **Afslut** | kodetrin | Finder kortets eget PR med `gh` og afgør kortet på GitHubs tilstand. | Merget (allerede, eller squash-merget nu) | Lukket uden merge, konflikt, røde checks, ændringer ønsket, udkast, ventetid udløbet |
| **Rettet** / **Stoppet** | ingen | Endestationer. | | |

«Failure» er ALP v1's ene binære kanal, og linjen bruger den som «går ikke videre af
sig selv», ikke kun som «noget gik galt». Hver station skriver sin grund i første linje
af kortkommentaren: `UDFALD: …`.

### Porten

Godkend på agentics.dk, så merger «Afslut» PR'et når checks er grønne. Har du allerede
merget PR'et på GitHub, skal porten stadig godkendes; kortet flytter sig ikke af sig
selv, og «Afslut» ser at PR'et er merget og lukker kortet som «Rettet». Vil du ikke have
rettelsen, så luk PR'et på GitHub og flyt kortet til «Stoppet». Godkender du alligevel
porten for et lukket PR, ender kortet i «Stoppet» — «Afslut» tager aldrig et andet kort.

### Accept på bevis

Ingen station accepteres på sin egen påstand:

- «Ret» melder kun `success` når `gh pr view` viser et åbent PR fra kortets gren, i
  projektets eget repo, med kortets markør — og grenen findes på remoten (`git ls-remote`).
- Testen skal fejle før rettelsen og bestå efter. En test der består uden rettelsen,
  rammer ikke fejlen.
- «Afslut» melder kun `success` når GitHub bagefter siger `MERGED` — ikke fordi
  `gh pr merge` gav exit 0.

## Grenkonvention — og hvordan «Afslut» finder kortets PR

Der kan være mange bugfix-PR'er åbne på én gang, ét pr. kort. «Afslut» skal derfor
finde netop dette korts PR, ikke «det nyeste med præfikset».

«Ret» opretter grenen `alp/bug-<de første 8 tegn af kort-id'et>` og skriver
`<!-- alp-bug-fix kort:<hele kort-id'et> -->` som sidste linje i PR-beskrivelsen.

«Afslut» er et kodetrin. Runneren eksporterer `AGENTICS_TASK_ID` (kortets id) og
`AGENTICS_ASSEMBLY_LINE_ID` til kodetrin fra **pks 7.52.0**. `tools/finish.sh` regner
grenen ud fra id'et og tæller kun et PR der opfylder alle tre:

1. grenen er præcis `alp/bug-<8 tegn>`,
2. grenen ligger i projektets eget repo (aldrig en fork — i et offentligt repo kan
   enhver åbne et fork-PR fra en gren med samme navn),
3. beskrivelsen bærer præcis `<!-- alp-bug-fix kort:<hele id> -->`, med den afsluttende
   ` -->` — så et id der begynder som et andet, ikke matcher.

Har kortet flere PR'er fra grenen, vælges det åbne før det mergede før det lukkede.
Merget → «Rettet». Lukket uden merge → «Stoppet». «Afslut» merger med
`--match-head-commit`, så kun den commit hvis checks den lige har læst, kan blive merget,
og den tjekker gren og markør igen lige før.

**Kendte grænser:**

- **Mangler `AGENTICS_TASK_ID`** (en runner før pks 7.52.0), stopper «Afslut» med
  `UDFALD: fejl — runneren gav ikke kortets id …`. Den gætter aldrig. Opdatér runneren
  og flyt kortet tilbage, eller merg på GitHub og flyt kortet.
- **De første 8 tegn af et kort-id er et tidsstempel i millisekunder.** To kort oprettet
  i samme millisekund får samme gren. «Ret» stopper så med `UDFALD: gren findes`, og
  «Afslut» merger aldrig et åbent PR fra grenen der ikke bærer netop dette korts markør.

## Det projektet skal have

1. **`gitUrl` = repoet der skal rettes**, på GitHub. Stationerne står i projektets
   checkout; runnerens legitimationssocket udsteder et GitHub-token til netop det repo.
   Tokenet skal kunne pushe en gren, oprette og merge PR'er.
2. **Et område der kan testes i containeren.** Linjens devcontainer har Node 22,
   .NET (LTS) og Go. Andre SDK-versioner må «Ret» installere i `$HOME`. Linjen kører kun
   den fokuserede test og typecheck for de berørte filer — ikke hele monorepoets byg,
   ingen e2e, ingen `aspire start`. Kan området ikke testes uden en kørende applikation,
   stopper «Ret» med `UDFALD: kan ikke teste`.
3. **Branch protection** bestemmer det sidste ord: kræver repoet et review fra en anden
   end tokenets ejer, kan «Afslut» ikke merge, og kortet ender i «Stoppet» med grunden.
   Merg så på GitHub og flyt kortet.

## Store repoer og submodules

Linjen initialiserer aldrig submodules (`git submodule update`, `--recursive`). Ligger
årsagen inde i en submodule-mappe, stopper «Undersøg» med
`UDFALD: i et submodule — <sti>`: det er et andet repos fejl og et kort på dét repos
linje.

## Offentlige repoer

Diagnosen på kortet må nævne en sikkerhedsfejl (hvad og hvor, aldrig hvordan den
udnyttes) og udskriver aldrig værdien af en secret. I et offentligt repo kopierer «Ret»
hverken kortets tekst, logudsnit eller diagnosen ordret ind i PR'et, og en
sikkerhedsfejl beskrives kun som «se kortet på agentics.dk». Et offentligt PR afslører
kun det ændringen selv afslører.

## Hvorfor stationerne kloner linjen selv

Stationerne står i **projektets** repo. Værktøjerne (`tools/gh.sh`, `tools/finish.sh`)
ligger i dette repo og hentes forfra hver kørsel (`git clone --depth 1`), så en rettelse
her slår igennem uden re-import. `tools/gh-env.sh` henter `gh` fra cli/cli's release og
tjekker den mod releasens checksumfil, eksporterer selv `PATH` (et kodetrin er ét
`bash -lc`), og sætter `GH_TOKEN` fra git's credential helper.

Linjen er bygget over [alp-weekly-vibecheck](https://github.com/pksorensen/alp-weekly-vibecheck)
og deler dens værktøjer og devcontainer.
