# ROADMAP — PMTracker

Firemní time tracker (Flutter iOS+Android nad Supabase, geofence ověřený na serveru)

Rozdíl mezi plánem a skutečným stavem k **31. 12. 2026**, ověřeno proti hlavní větvi repa. Co z repa ověřit nejde, je označené „neověřeno“.

## Stav

- Stav: rozestavěné (Fáze 1 MVP v kódu, pilot nezačal)
- Poslední commit 2026-12-19
- Sdílené balíčky: žádné; chybí Ol1n Pass, telemetrie, žádost o hodnocení

## Zbývá

- [ ] Pilot: jedna parta do 10 lidí, 4 týdny vedle ručního výkazu; předpoklady z `docs/pilot-runbook.md` (checklist 7 bodů: backend podle `docs/pilot-backend.md`, info pro zaměstnance zkontrolované právníkem, CSV lidí a zakázek, ověřený okruh zakázky, skupiny testerů, build proti pilotnímu projektu, potvrzené prahy)
- [ ] Otevřené otázky od klienta: hierarchie zakázka vs. projekt, jedna firma nebo SaaS, GDPR právní základ a DPA (`docs/DECISIONS.md` §Otevřené otázky)
- [ ] Fáze 2: schvalování výkazů, push notifikace (FCM), anti-fraud (mock-location), live dashboard, NFC/QR check-in, export Excel/PDF (`docs/PLAN.md` §9, `docs/DECISIONS.md`)
- [ ] Fáze 3: PM vrstva (sazby, budgety, projekt→fáze→úkoly, plánování kapacit, cross-roster vytížení) (`docs/PLAN.md` §10)
- [ ] Fáze 4: multi-tenant SaaS, integrace Pohoda/Money S3/ABRA, web admin (`docs/PLAN.md` §11)
- [ ] Ověřit, že všechny body Fáze 1 jsou hotové (reporty, CSV import, auto-stop přes pg_cron, store buildy): kód pro features auth/tracking/jobs/roster/reports/admin existuje, úplnost neověřena

## Údržba

Po milníku odškrtni hotové, doplň nové a oprav datum. Podrobnosti patří do plánů, tady je jen výtah.
