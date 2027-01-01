# Vydání pro testery

Build pro testery vzniká z tagu `vX.Y.Z-alpha.N`. Workflow **Release iOS** ho
nahraje do TestFlightu, **Release Android** do Firebase App Distribution, oba
přiloží soubory ke GitHub Release. Do obchodů se tím nic neposílá.

Pravidla a nástroj jsou v repu `Distribution` (`distctl`). Tady je jen to, co
je pro PMTracker jiné.

## Postup

```bash
distctl doctor pmtracker      # nesmí hlásit error
distctl release pmtracker --tag v1.0.0-alpha.2          # nanečisto
distctl release pmtracker --tag v1.0.0-alpha.2 --apply  # tag, push, sledování CI
```

Tag se dělá z `main`. `distctl release` taguje HEAD checkoutu, který dostane
v `--path`; ověř, že je na aktuálním `main`.

Verze buildu je z tagu (`v1.0.0-alpha.2` → `1.0.0`), číslo buildu je číslo běhu
workflow. `version` v `pubspec.yaml` se kvůli tagu nemění.

## Proti kterému backendu build jde

Adresu a klíč bere build ze secrets `SUPABASE_URL` a
`SUPABASE_PUBLISHABLE_KEY`. Repo má jednu sadu: build z tagu jde vždy proti
projektu, který v nich zrovna je. Přepnutí na pilotní projekt popisuje
`docs/pilot-backend.md`, krok 8. Když je některý secret prázdný, workflow
skončí hned v kroku „Check backend defines“.

Schéma bere build z proměnné repa `DART_DEFINES` (`SUPABASE_SCHEMA=pmtracker`),
bez ní čte `public`. Stejný krok se před buildem zeptá API na to schéma:

| Odpověď API | Co krok udělá |
|---|---|
| 200 nebo „permission denied“ (schéma existuje a je vystavené) | pokračuje |
| `PGRST106` (schéma není vystavené v API) | pokračuje, varování je v souhrnu běhu: build nenačte data, dokud schéma někdo nevystaví |
| cokoli jiného (špatná adresa, neplatný klíč) | zastaví build |

## Odchylky od golden workflowů

`release-ios.yml` a `release-android.yml` jsou golden z `Distribution`
(`scripts/align-project.sh`) se třemi odchylkami. Po každém dalším zarovnání
je vrať; v souborech jsou označené komentářem `Deviation from golden`.

1. Krok **Generate code (Riverpod)** za `flutter pub get`: soubory `*.g.dart`
   nejsou v gitu.
2. Krok **Check backend defines**: prázdný `SUPABASE_URL` nebo
   `SUPABASE_PUBLISHABLE_KEY` zastaví build, stejně jako backend, který na
   schéma z `DART_DEFINES` neodpovídá.
3. V krocích buildu `--dart-define` pro oba klíče ze secrets.

`ci.yml` zarovnaný není: má navíc generování kódu a mění ho otevřené PR.
`align-project.sh` ho přepíše, proto ho po zarovnání vrať
(`git checkout -- .github/workflows/ci.yml`).

## Secrets

Jen názvy; hodnoty nastavuje `distctl secrets` nebo vlastník repa.

| Skupina | Názvy |
|---|---|
| Backend | `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` |
| Android podpis | `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` |
| Firebase | `FIREBASE_ANDROID_APP_ID`, `FIREBASE_SERVICE_ACCOUNT_KEY` |
| iOS podpis | `IOS_P12_BASE64`, `IOS_P12_PASSWORD`, `IOS_KEYCHAIN_PASSWORD`, `IOS_PROVISION_PROFILE_BASE64`, `IOS_TEAM_ID` |
| App Store Connect | `APP_STORE_CONNECT_API_KEY_ID`, `APP_STORE_CONNECT_API_ISSUER_ID`, `APP_STORE_CONNECT_API_KEY_BASE64` |

## Kdo build dostane

- **Firebase App Distribution:** skupina `alfa` (interní testeři).
- **TestFlight:** interní skupina `Alfa`. Workflow po nahrání ověří, že
  skupina existuje, a když ne, varuje.

Lidé z pilotní party do těchto skupin nepatří:

- Skupina `alfa` ve Firebase je společná pro všechny appky v projektu. Pilotní
  parta potřebuje vlastní skupinu (například `pmtracker-pilot`) a build se jí
  přidá v konzoli Firebase u konkrétního vydání.
- Interní skupina TestFlightu bere jen uživatele účtu App Store Connect.
  Lidé z cizí firmy potřebují **externí** skupinu. První build pro ni prochází
  Beta App Review a potřebuje přihlašovací údaje pro kontrolu (viz níže).

## Poloha: zdůvodnění pro kontrolu v obchodech

Aplikace žádá jen o polohu při používání (`NSLocationWhenInUseUsageDescription`
na iOS, `ACCESS_FINE_LOCATION` a `ACCESS_COARSE_LOCATION` na Androidu).
O polohu na pozadí nežádá.

Text, který iOS ukáže u žádosti o oprávnění (`app/ios/Runner/Info.plist`):

> PMTracker ověřuje, že jste na místě zakázky, když zahajujete měření času.
> Poloha se nikam neukládá, ukládá se jen výsledek ověření.

Poznámka pro App Review a Beta App Review (pole Notes):

> PMTracker is a time-tracking tool for companies whose staff work on job
> sites. Accounts are created by the employer; there is no public sign-up.
> Use the demo account below.
>
> Location is requested "While Using the App" only. It is read once when the
> user taps Start; stopping a timer reads no location. The server compares it with the job site radius
> and stores only the result (on site / off site). Coordinates are not
> stored and there is no background location.
>
> To test: sign in, tap "Zahájit výkaz", pick the job. The demo job has no
> location set, so the timer starts from anywhere. Tap "Ukončit výkaz" to
> stop.

Tohle je stručná podoba; úplná poznámka s překladem popisků je v
`store/beta.json` (`review_notes`) a ta se posílá.

### Demo účet pro Beta App Review a App Review

Externí skupina TestFlightu (lidé z pilotní firmy) projde u prvního buildu
kontrolou Beta App Review. Kontrolor se musí přihlásit, proto potřebuje účet.

Demo účet je vlastní firma „PMTracker Demo“ s jedním člověkem v roli vedoucího
a jednou zakázkou **bez souřadnic**. U zakázky bez místa server polohu
neověřuje, takže kontrolor nemusí být na stavbě. Vedoucí vidí i zakázky,
reporty a export, data pilotní firmy nevidí (jiná firma, odděluje je RLS).

Založení v projektu a ve schématu, proti kterému build jde (`SUPABASE_SCHEMA`
vynech, když build čte `public`):

```sh
SUPABASE_SCHEMA=pmtracker node --env-file=.env scripts/setup-company.mjs \
  --company "PMTracker Demo" --people scripts/templates/review-people.csv \
  --jobs scripts/templates/review-jobs.csv --out run/review-ucet.csv
```

Skript vypíše dvě upozornění (zakázka nemá místo, firma nemá správce). Obě jsou
u demo účtu záměr. Heslo zapíše do `run/review-ucet.csv`; ten soubor do repa
nepatří. S `--dry-run` jen ukáže, co by založil. Schéma musí být vystavené
v API (`docs/pilot-backend.md`, Sdílený projekt, krok 3), jinak skript skončí
chybou `PGRST106` a nezaloží nic.

Texty pro kontrolu jsou v `store/beta.json`: poznámka pro kontrolora (Review
Notes, anglicky, bez přihlašovacích údajů), popis pro testery a co testovat
(anglicky a česky), skupina `Pilot`. Do App Store Connect je posílá `distctl`
z repa Distribution:

```sh
bin/distctl beta review pmtracker --path <checkout PMTrackeru>           # jen čte a vypíše, co chybí
bin/distctl beta review pmtracker --path <checkout PMTrackeru> --apply   # odešle, pouští vlastník
```

S `--apply` se zeptá na přihlašovací jméno a heslo demo účtu (obojí je
v `run/review-ucet.csv`, heslo se při psaní nezobrazí), ukáže souhrn a odešle
až po odpovědi `ano`. Kontakt pro kontrolu bere z privátních poznámek vlastníka,
e-mail je vždy `business@olin.now`.

Stejné údaje patří později do App Review Information u vydání do obchodu.
Když heslo přestane platit: `--reset-password` s e-mailem demo účtu a nové
heslo poslat znovu přes `distctl beta review … --apply`.

Před odesláním do kontroly ověř, že se demo účtem dá na buildu přihlásit
a zahájit i ukončit výkaz. Na skutečném zařízení zatím neověřeno.

Google Play, Bezpečnost dat (odpovídá `store/forms.json`):

| Otázka | Odpověď |
|---|---|
| Shromažďuje aplikace polohu? | ano, přesnou |
| Účel | funkce aplikace |
| Sdílí se s třetími stranami? | ne |
| Je sběr povinný? | ano, bez polohy nejde měření zahájit |
| Zpracování | souřadnice se neukládají, ukládá se jen výsledek ověření |
| E-mail | ano, přihlášení |
| Jiný obsah od uživatele | ano, důvod zahájení mimo místo |
| Šifrování při přenosu | ano |
| Žádost o smazání | e-mailem na `business@olin.now` nebo u správce firmy |

Prohlášení o poloze na pozadí se v Play nevyplňuje: aplikace o ni nežádá.

`distctl forms pmtracker` uvádí u přístupu pro kontrolu „bez přihlášení“. Pro
PMTracker to neplatí: kontrola potřebuje demo účet.

## Stránky pro obchody

`docs/index.html`, `docs/privacy.html` a `docs/support.html` jdou na GitHub
Pages z `main /docs`:

- Privacy URL: `https://lioilsources.github.io/PMTracker/privacy.html`
- Support URL: `https://lioilsources.github.io/PMTracker/support.html`
- Marketing URL: `https://olin.now/pmtracker`

Zásady popisují, co build opravdu dělá. Když se změní práce s polohou nebo
doba uložení, uprav `docs/privacy.html` ve stejném PR.

## Ruční kroky v účtech

Aktuální seznam vypíše `distctl checklist pmtracker`.
