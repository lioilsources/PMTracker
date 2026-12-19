# Backend pro pilot

Postup, jak postavit samostatný projekt Supabase pro pilotní provoz. Vývojový
(alfa) projekt zůstává, jak je: má testovací účty s veřejnými hesly a do pilotu
nepatří.

Kroky 3 až 5 a 9 se v CI zkouší proti lokálnímu Supabase při každém PR
(workflow **Backend**, `.github/workflows/backend.yml`). Kroky 1, 2 a 6 až 8 se
dělají v dashboardu a zkoušené nejsou.

| Krok | Kdo | Kde |
|---|---|---|
| 1. Nový projekt v EU | vlastník účtu | dashboard |
| 2. Klíče do `.env.pilot` | vlastník účtu | dashboard, soubor |
| 3. `supabase link`, `supabase db push` | kdokoli s `.env.pilot` | terminál |
| 4. Kontrola backendu | kdokoli | terminál |
| 5. Založení firmy z CSV | kdokoli | terminál |
| 6. Nastavení Auth | vlastník účtu | dashboard |
| 7. SMTP | zatím není potřeba | dashboard |
| 8. Klíče pro pilotní build | vlastník repa | GitHub secrets |
| 9. Zálohy | kdokoli, jednou týdně | terminál |

Potřebuješ Supabase CLI 2.117 nebo novější a Node 22 nebo novější.

Když nový projekt založit nejde (účet má obsazené oba projekty tarifu Free),
platí místo kroků 1, 3, 4, 6, 8 a 9 část [Sdílený projekt](#sdílený-projekt)
na konci.

## 1. Nový projekt

V dashboardu Supabase založ nový projekt:

- **Region:** Frankfurt (`eu-central-1`), stejně jako vývojový projekt. Data
  o poloze a docházce zůstanou v EU.
- **Heslo k databázi:** vygeneruj a ulož do správce hesel. Potřebuje ho krok 3.
- **Tarif:** viz tabulka. Rozhodnutí je na vlastníkovi účtu.

| | Free | Pro |
|---|---|---|
| Automatické denní zálohy | ne | ano, 7 dní zpět |
| Uspání projektu | může nastat při nízké aktivitě během 7 dní | ne |
| Obnova k okamžiku (PITR) | ne | placený doplněk |

Zdroj: dokumentace Supabase, stránky *Database Backups* a *Production
Checklist*, stav k 18. 12. 2026. Na tarifu Free je záloha jen to, co si
uděláš sám podle kroku 9.

## 2. Klíče

Zkopíruj `.env.example` na `.env.pilot` a vyplň ho z dashboardu
(Project Settings → API Keys). Soubor je v `.gitignore` (`.env.*`).

| Proměnná | K čemu | Kam smí |
|---|---|---|
| `SUPABASE_URL` | adresa projektu | do appky, do GitHub secrets |
| `SUPABASE_PUBLISHABLE_KEY` | klíč pro appku, chrání ho RLS | do appky, do GitHub secrets |
| `SUPABASE_SECRET_KEY` | obchází RLS, zakládá účty | jen do `.env.pilot` |
| `SUPABASE_DB_PASSWORD` | heslo z kroku 1 | jen do `.env.pilot` |

`.env` nech na vývojovém projektu. `scripts/run.sh` čte vždy `.env`, takže
appka z vývojového stroje jde dál proti vývojovému projektu.

## 3. Schéma

```bash
set -a; source .env.pilot; set +a
supabase link --project-ref <ref projektu z jeho adresy>
supabase db push --dry-run     # vypíše migrace, nic nezmění
supabase db push
```

`supabase link` přepne tenhle checkout na pilotní projekt. Zpět na vývojový se
vrátíš stejným příkazem s jeho ref. Než pustíš `db push`, vždy se podívej na
`--dry-run`: uvidíš, na který projekt a které migrace jdou.

`db push` nasadí všechny soubory ze `supabase/migrations/` včetně rozšíření
PostGIS a pg_cron a naplánování úlohy `pmtracker-auto-stop`. Ta každých pět
minut zastaví měření, které běží déle než 12 hodin, a zapíše to do
`audit_log`. V dashboardu se kvůli pg_cron nic nenastavuje.

Nepoužívej:

- `supabase db push --include-seed` a `scripts/create-test-users.mjs`. Založí
  účty `…@pmtracker.test`, jejichž hesla jsou ve veřejném repu.
- `supabase config push`. Poslal by do projektu lokální `supabase/config.toml`:
  `site_url` na `127.0.0.1`, zapnutou registraci a heslo od šesti znaků.
  Auth se nastavuje ručně podle kroku 6.

## 4. Kontrola

```bash
supabase db query --linked -f supabase/checks/pilot_backend.sql
```

Dotaz jen čte. Vrátí jeden řádek na kontrolu se stavem `ok`, `pozor` nebo
`CHYBA`. S `CHYBA` do projektu lidi nepouštěj.

| Kontrola | Co znamená chyba |
|---|---|
| PostGIS ve schématu extensions | nedoběhla migrace `harden_security` |
| funkce pro appku existují | nedoběhl `db push` |
| nepřihlášený nezavolá žádnou funkci | nedoběhla migrace `harden_security` |
| RLS na všech tabulkách v public | tabulka je čitelná komukoli s klíčem pro appku |
| roli a vedoucího mění jen správce | nedoběhla migrace `protect_profile_columns`; člen by si mohl sám nastavit roli správce |
| auto-stop je naplánovaný (pg_cron) | nedoběhla migrace `schedule_auto_stop` |
| auto-stop naposledy doběhl | úloha padá; podívej se do `cron.job_run_details` |
| žádné měření neběží déle než 12 hodin | auto-stop neběží |
| aktivní zakázky mají místo (`pozor`) | u zakázky bez místa server polohu neověřuje |
| každý účet má profil (`pozor`) | účet se přihlásí, ale nic neuvidí |
| žádné testovací účty s veřejným heslem | v projektu jsou účty `…@pmtracker.test` |

Hned po `db push` je u „auto-stop naposledy doběhl“ stav `pozor`: první běh
přijde do pěti minut. Stejný dotaz pouštěj během pilotu jednou týdně.

## 5. Firma, lidé a zakázky

Appka nemá registraci ani pozvánky. Účty zakládá správce skriptem:

```bash
node --env-file=.env.pilot scripts/setup-company.mjs --company "Firma s.r.o." \
     --people lide.csv --jobs zakazky.csv --dry-run
```

Šablony jsou ve `scripts/templates/`. Bez `--dry-run` skript zapíše a hesla
nových účtů uloží do souboru v `run/` (v `.gitignore`, práva 600). Hesla
předej lidem osobně a soubor smaž. Soubory `lide.csv` a `zakazky.csv` obsahují
jména a e-maily: drž je mimo repo, nebo v `run/`.

Skript jde pustit znovu. Přidá, co přibylo, zakázky srovná podle souboru a nic
nemaže. Člověka, který skončil, odeber v dashboardu (Authentication → Users);
jeho záznamy času zůstanou.

Zapomenuté heslo:

```bash
node --env-file=.env.pilot scripts/setup-company.mjs --reset-password <e-mail člověka>
```

Nové heslo se uloží do souboru v `run/`, staré přestane platit.

## 6. Auth

V dashboardu, Authentication:

| Nastavení | Hodnota | Proč |
|---|---|---|
| Allow new users to sign up | vypnuto | účty zakládá jen správce; jinak se s klíčem z appky zaregistruje kdokoli |
| Confirm email | zapnuto | pojistka pro případ, že se registrace znovu zapne |
| Site URL | `https://lioilsources.github.io/PMTracker/` | appka odkazy z e-mailů zatím nepoužívá; nesmí tam zůstat `localhost` |
| Minimum password length | 12 | skript generuje 14 znaků |
| Anonymous sign-ins | vypnuto | appka je nepoužívá |

Účet bez profilu se přihlásí, ale neuvidí nic: všechna data chrání RLS podle
profilu. Vypnutá registrace je přesto nutná, protože zapnutá dovolí plnit
`auth.users` cizími účty.

## 7. SMTP

Do pilotu není potřeba: appka neposílá pozvánky ani odkazy na obnovu hesla.

Až přijdou pozvánky nebo obnova hesla e-mailem, bude vlastní SMTP nutné.
Vestavěná pošta Supabase pošle 2 zprávy za hodinu, jen na adresy členů týmu
projektu, a podle dokumentace není určená pro produkci (stránka *Send emails
with custom SMTP*, stav k 18. 12. 2026). Po zapnutí vlastního SMTP
v dashboardu je limit 30 zpráv za hodinu a mění se v Authentication → Rate
Limits. Odesílatel a doména jsou rozhodnutí vlastníka.

## 8. Klíče pro pilotní build

Build pro testery bere adresu a klíč z GitHub secrets `SUPABASE_URL`
a `SUPABASE_PUBLISHABLE_KEY` (`--dart-define` v
`.github/workflows/release-*.yml`). Repo má jednu sadu, takže po přepsání
půjde každý další build z tagu proti pilotnímu projektu:

```bash
set -a; source .env.pilot; set +a
gh secret set SUPABASE_URL --body "$SUPABASE_URL"
gh secret set SUPABASE_PUBLISHABLE_KEY --body "$SUPABASE_PUBLISHABLE_KEY"
```

Starší build (alfa) dál mluví s vývojovým projektem. Lidé v pilotu musí mít
build vydaný až po přepsání secrets, jinak se pilotním účtem nepřihlásí.

`SUPABASE_SECRET_KEY` do GitHub secrets ani do appky nepatří.

## 9. Zálohy

```bash
mkdir -p run/backup
supabase db dump --linked --data-only --use-copy --schema public,auth \
     -f run/backup/data-$(date +%F).sql
```

Soubor obsahuje účty (včetně otisků hesel), profily, zakázky a záznamy času.
Patří mimo repo (`run/` je v `.gitignore`) a na šifrovaný disk. Schéma se
nezálohuje, je v migracích.

Obnova do prázdného projektu se stejným schématem (po `supabase db push`):

```bash
psql "<connection string z dashboardu>" --single-transaction -v ON_ERROR_STOP=1 \
     -c 'SET session_replication_role = replica' -f run/backup/data-RRRR-MM-DD.sql
```

Dump a obnovu zkouší CI proti lokálnímu Supabase: po obnově sedí počty účtů,
profilů, zakázek, přiřazení a záznamů, součet odpracovaných sekund i otisky
hesel. Proti hostovanému projektu obnova zkoušená není.

Během pilotu: záloha jednou týdně a před každým `supabase db push`.

## Po pilotu

- Export výkazů za celé období ulož k vyhodnocení.
- Rozhodni, jestli projekt zůstane (ostrý provoz), nebo se smaže. Smazání je
  nevratné a dělá ho vlastník účtu.
- Vrať GitHub secrets na vývojový projekt, pokud pilotní projekt končí.

## Sdílený projekt

Varianta pro účet, kde nový projekt založit nejde: PMTracker žije ve schématu
`pmtracker` projektu, který už slouží jiné appce. Databáze, API i přihlašování
jsou společné, tabulky a funkce oddělené.

Celý postup se zkouší v CI proti lokálnímu Supabase při každém PR (workflow
**Backend**, job „Shared project (schema pmtracker)“): instalace vedle
obsazeného `public`, shoda obou schémat, založení firmy, měření a export přes
API, kontrola, auto-stop. Proti hostovanému projektu zkoušený není.

### Který projekt sdílet

Stav k 19. 12. 2026 (`supabase projects list`, `supabase backups list`, repa):

| | Vývojový projekt PMTrackeru | Projekt hry Archion (repo OrbitronTactics) |
|---|---|---|
| Region | `eu-central-1` (Frankfurt) | `eu-west-1` (Irsko) |
| Co v něm běží | zkušební data, build alpha.1 | ostrá hra, verze 1.0.2 v obchodech |
| Přihlašování | e-mail a heslo, registrace jde vypnout | anonymní přihlášení hráčů, registraci vypnout nejde |
| Zálohy | žádné automatické, bez PITR | žádné automatické, bez PITR |
| Historie migrací (`supabase db push`) | naše | cizí |
| PostGIS, pg_cron | oboje je | pg_cron podle migrací hry je; PostGIS neověřeno, instalace by ho přidala |

Oba projekty jsou v jedné organizaci a žádný nemá automatické zálohy, což
odpovídá tarifu Free; tarif sám z CLI vyčíst nejde.

**Doporučení: vývojový projekt PMTrackeru.** Je ve Frankfurtu, dá se v něm
vypnout registrace a nic cizího v něm neběží. V projektu hry by docházka lidí
sdílela přihlašování s anonymními hráči a s otevřenou registrací a každá naše
chyba by mířila na ostrou hru. Rozhoduje vlastník účtu.

### Co sdílení znamená

| Oblast | Dopad |
|---|---|
| Uživatelé | Jedna tabulka `auth.users` pro obě appky. Účet druhé appky se do PMTrackeru přihlásí, ale nemá profil, takže nevidí nic a funkce odpoví „Profile not found“ (RLS, zkouší testy). Stejný e-mail je v obou appkách tentýž účet s jedním heslem. |
| Registrace | Nastavení Auth je společné. V projektu hry musí zůstat zapnutá registrace i anonymní přihlášení; kdokoli s klíčem z appky si tam založí účet. K datům PMTrackeru se nedostane, ale účet vznikne. |
| Nepřihlášení | Schéma `pmtracker` nedává roli `anon` nic: ani tabulky, ani funkce (zkouší CI). |
| Klíče | Publishable i secret klíč jsou společné. Secret klíč v `.env.pilot` obchází RLS v celém projektu, tedy i u druhé appky. |
| Limity | Společné: velikost databáze, počet aktivních uživatelů za měsíc, přenos dat, limity přihlášení a e-mailů na IP a hodinu. |
| Zálohy a obnova | Záloha projektu z dashboardu vrací obě appky naráz. Naše záloha proto bere jen schéma `pmtracker`, bez `auth`; viz níže. |
| Migrace | `supabase db push` se proti sdílenému projektu z tohoto repa **nepouští**: historie migrací v projektu patří jedné appce. Schéma se instaluje souborem `supabase/shared/pmtracker.sql`. |
| pg_cron | Úloha se jmenuje `pmtracker-auto-stop-pmtracker` a volá funkci ve schématu. Úlohy druhé appky nemění. Běh je vidět ve společné `cron.job_run_details`. |
| PostGIS | Musí být ve schématu `extensions`. Když v projektu není, instalace ho tam přidá; když je jinde, instalace skončí chybou a nic nezmění. |
| Smazání | `DROP SCHEMA pmtracker CASCADE` a `SELECT cron.unschedule('pmtracker-auto-stop-pmtracker')` odstraní všechno naše. Účty v `auth.users` zůstanou. Nevratné, dělá vlastník účtu. |

### Postup

1. **Záloha před zásahem** (jen schéma, pro jistotu):

   ```bash
   supabase link --project-ref <ref sdíleného projektu>
   supabase db dump --linked --schema public -f run/backup/pred-pmtracker-$(date +%F).sql
   ```

   `supabase link` přepne checkout na sdílený projekt; `db dump` jinak cíl
   zvolit neumí.

2. **Instalace schématu.** Jedna transakce: buď se nainstaluje všechno, nebo
   se nezmění nic. Když schéma `pmtracker` už existuje, skončí chybou.

   ```bash
   supabase db query --linked --project-ref <ref sdíleného projektu> -f supabase/shared/pmtracker.sql
   ```

   Soubor je jeden příkaz (`DO` blok), protože `supabase db query` víc příkazů
   v souboru nevezme. `--project-ref` nechá tenhle checkout napojený tam, kde
   byl. V CI se takhle instaluje do lokální databáze; proti hostovanému
   projektu jde dotaz přes Management API a zkoušený není.

3. **Vystavení v API.** V dashboardu: Project Settings → Data API → Exposed
   schemas, přidat `pmtracker`. **Až po kroku 2.** Vystavené schéma, které
   neexistuje, shodí API celého projektu, tedy i druhé appce (PostgREST
   nenačte schéma; v CI to tak dopadlo).

4. **Kontrola.** Dotazy v `supabase/checks/` míří na `public`; nástroj je
   přepíše na schéma:

   ```bash
   mkdir -p run
   (cd tools/schemabundle && go run . rewrite < ../../supabase/checks/pilot_backend.sql) > run/check-pmtracker.sql
   supabase db query --linked --project-ref <ref sdíleného projektu> -f run/check-pmtracker.sql
   ```

   Ve sdíleném projektu neplatí dva řádky: „migrace“ ukazuje historii druhé
   appky a „každý účet má profil“ počítá i její uživatele.

5. **Klíče.** `.env.pilot` podle kroku 2 nahoře, s klíči sdíleného projektu
   a s řádkem `SUPABASE_SCHEMA=pmtracker`. Skript `setup-company.mjs` pak
   zakládá firmu do schématu (krok 5 nahoře beze změny).

6. **Build.** Appka bere schéma z `--dart-define=SUPABASE_SCHEMA`. Release
   workflowy ho čtou z proměnné repa:

   ```bash
   gh variable set DART_DEFINES --body "SUPABASE_SCHEMA=pmtracker"
   ```

   Secrets `SUPABASE_URL` a `SUPABASE_PUBLISHABLE_KEY` musí patřit sdílenému
   projektu (krok 8 nahoře). Od té chvíle jde každý build z tagu do schématu
   `pmtracker`; starší buildy dál čtou `public`.

7. **Auth.** Krok 6 nahoře platí jen tam, kde to druhá appka dovolí. Ve
   vývojovém projektu PMTrackeru beze změny, a navíc smaž šest účtů
   `…@pmtracker.test` (Authentication → Users): jejich hesla jsou ve veřejném
   repu.

### Zálohy ve sdíleném projektu

```bash
mkdir -p run/backup
supabase db dump --linked --data-only --use-copy --schema pmtracker \
     -f run/backup/pmtracker-$(date +%F).sql
```

Soubor obsahuje profily, zakázky, přiřazení a záznamy času, **ne účty**:
`auth` je společné a jeho obnova by přepsala i uživatele druhé appky. Když
účty zmizí, založí je znovu `setup-company.mjs` (lidé dostanou nová hesla)
a profily se obnoví ze zálohy podle e-mailu ručně. Obnova ve sdíleném
projektu zkoušená není.

### Pozdější migrace

Nová migrace v `supabase/migrations/` se do schématu dostane takto:

```bash
(cd tools/schemabundle && go run . migration ../../supabase/migrations/<soubor>.sql) > run/krok.sql
supabase db query --linked --project-ref <ref sdíleného projektu> -f run/krok.sql
```

Soubor `supabase/shared/pmtracker.sql` je generovaný a ručně se needituje. CI
ho při každém PR vyrobí znovu z migrací a porovná s tím v repu; když se liší,
stáhni artefakt `shared-schema` z běhu a soubor nahraď.
