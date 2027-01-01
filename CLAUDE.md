# PMTracker

## Účel
Firemní time tracker (Flutter iOS + Android) nad Supabase. Poloha se ověřuje
geofencem na serveru jen při zahájení měření a souřadnice se neukládají.
Při ukončení appka polohu nezjišťuje ani neposílá.

## Build a test
```
supabase start                             # lokální backend (Docker); seed se sám nepouští
supabase test db                           # pgTAP testy v supabase/tests (v CI job Backend)
cd app && flutter pub get
dart run build_runner build --delete-conflicting-outputs   # *.g.dart nejsou v gitu
flutter analyze --no-fatal-infos && flutter test           # gate, stejně jako CI
./scripts/run.sh                          # flutter run s klíči z .env
./scripts/build-apk.sh                    # release APK pro testery
```

## Mapa
- `app/` — Flutter appka; `lib/core` (router, theme, Supabase klient), `lib/features` (auth, tracking, jobs, roster, reports, admin), `lib/shared`.
- `supabase/` — migrace, pgTAP testy (`tests/`), `checks/pilot_backend.sql` (kontrola nasazeného backendu, jen čte), `seed.sql`, `config.toml`, `shared/pmtracker.sql` (generovaná instalace do schématu `pmtracker` sdíleného projektu), `shared/compare.sql` a `shared/export.sql` (porovnání obou schémat a kopie dat, každé jedním dotazem pro `supabase db query`).
- `tools/schemabundle/` — Go nástroj, který `shared/pmtracker.sql` vyrábí a přepisuje dotazy a migrace na jiné schéma.
- `scripts/` — spouštění, build APK, `setup-company.mjs` (firma z CSV, šablony v `scripts/templates/`).
- `docs/` — `DECISIONS.md` (architektonická rozhodnutí), `PLAN.md` (fáze POC → MVP → PM), `pilot-backend.md` (projekt Supabase pro pilot), `pilot-runbook.md` (postup pilotu), `pilot-informace-pro-zamestnance.md` (návrh pro právníka), `release.md` (buildy pro testery, odchylky od golden workflowů); `index.html`, `privacy.html`, `support.html` jdou na GitHub Pages.
- `.github/workflows/` — CI, Backend (lokální Supabase) a release workflowy (golden z `Distribution` s odchylkami, viz `docs/release.md`).
- `store/forms.json` — co appka sbírá, podklad pro formuláře obchodů (`distctl forms`); `store/beta.json` — texty pro Beta App Review a testery TestFlightu (`distctl beta review`).

## Invarianty
- `time_entries` se zapisují jen přes RPC `start_tracking()` / `stop_tracking()`; přímé INSERT/UPDATE/DELETE blokuje RLS.
- Žádné syrové souřadnice v DB: server spočte `ST_DWithin`, uloží `within_geofence` a souřadnice zahodí.
- Role member / manager / admin vynucuje databáze (RLS), ne appka.
- `SUPABASE_SECRET_KEY` obchází RLS: jen pro `scripts/setup-company.mjs`, nikdy do appky.
- `supabase/shared/pmtracker.sql` se needituje ručně; CI ho porovnává s migracemi. Proti sdílenému projektu se nepouští `supabase db push`.
- Nasazená migrace se nemění; oprava je nová migrace. `supabase config push` se nepouští (viz `docs/pilot-backend.md`).

## Kam dál
README, `docs/DECISIONS.md`, `docs/PLAN.md`, `docs/pilot-backend.md`, `docs/release.md`, `Prompts/`.
