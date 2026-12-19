# Informace pro zaměstnance o aplikaci PMTracker

> **NÁVRH PRO PRÁVNÍKA.** Tento text není právní dokument a zaměstnancům se
> v této podobě nepředává. Popisuje pravdivě, co aplikace technicky dělá
> (stav repozitáře k 18. 12. 2026). Právní základ, doby uložení, znění
> a způsob předání určí právník se zaměstnavatelem. Místa k doplnění jsou
> v hranatých závorkách. Otázky pro právníka jsou na konci.

## K čemu aplikace slouží

[Zaměstnavatel] zkouší od [datum] do [datum] aplikaci PMTracker pro evidenci
odpracovaného času na zakázkách. Zkouška se týká party [název] a trvá čtyři
týdny.

Po dobu zkoušky se dál vede ruční výkaz jako dosud. **Mzda se počítá z ručního
výkazu.** Údaje z aplikace slouží jen k porovnání, jestli aplikace měří
správně. [Ke mzdě, hodnocení ani postihům se nepoužijí. — potvrdit]

## Co aplikace dělá

- Když na stavbě stisknete **Zahájit výkaz**, telefon zjistí polohu a pošle ji
  na server. Server spočítá, jestli jste v okruhu zakázky ([okruh] metrů od
  stavby), a uloží jen výsledek: **na místě**, nebo **mimo místo**.
- Když jste mimo místo, aplikace se zeptá na důvod. Měření se zahájí, záznam
  je označený a důvod vidí váš vedoucí.
- Když stisknete **Ukončit výkaz**, uloží se čas ukončení. Polohu při tom
  aplikace nezjišťuje.
- Když měření zapomenete ukončit, po 12 hodinách se ukončí samo a záznam se
  označí jako ukončený automaticky.

## Co aplikace nedělá

- **Nesleduje vás během dne.** Polohu zjišťuje jen ve chvíli, kdy stisknete
  **Zahájit výkaz**. Během měření ani při ukončení ji nezjišťuje a na pozadí
  neběží.
- **Neukládá, kde jste byli.** Souřadnice se po výpočtu zahodí. V databázi je
  jen údaj „na místě“ / „mimo místo“.
- Nemá přístup ke kontaktům, fotkám, zprávám ani k ničemu dalšímu v telefonu.
  Jediné oprávnění, o které žádá, je poloha při používání aplikace.

## Jaké údaje se ukládají

| Údaj | Odkud | Kdo ho vidí |
|---|---|---|
| jméno, role, kdo je váš vedoucí | zadá zaměstnavatel | všichni uživatelé aplikace ve firmě |
| e-mail | zadá zaměstnavatel | jen provozovatel systému |
| přiřazení k zakázkám | zadá zaměstnavatel | všichni uživatelé aplikace ve firmě |
| čas zahájení a ukončení, zakázka | vzniká stiskem tlačítka | vy, váš vedoucí, vedoucí zakázky, správce |
| na místě / mimo místo | spočítá server při zahájení | stejně jako čas |
| důvod zahájení mimo místo | napíšete vy | stejně jako čas |
| označení „ukončeno automaticky“ | server po 12 hodinách | stejně jako čas |
| záznam o zahájení mimo místo a o automatickém ukončení (kdo, kdy, která zakázka, důvod) | server | správce |
| technické údaje o přihlášení (čas, IP adresa, typ zařízení) | služba pro přihlašování | jen provozovatel systému |

Správce je uživatel s rolí správce ve vaší firmě. Ostatní členové party vaše
záznamy času nevidí. Vidí vaše jméno, roli a přiřazení k zakázkám.

## Kde údaje jsou a kdo je zpracovává

- Databázi provozuje služba Supabase v datovém centru ve Frankfurtu (EU).
- Aplikaci do telefonu dostanete přes TestFlight (Apple) nebo Firebase App
  Distribution (Google). Těmto službám se kvůli pozvánce předá váš e-mail.
- [Správce údajů: zaměstnavatel, IČO, adresa.]
- [Provozovatel aplikace: doplnit.]

## Jak dlouho se údaje uchovávají

[Doplnit. Návrh: údaje ze zkoušky se smažou do 30 dnů po jejím vyhodnocení,
pokud aplikace nepřejde do běžného provozu. O přechodu do běžného provozu
budete informováni zvlášť.]

## Když nemáte signál nebo aplikace nefunguje

Zapište si čas na papír a řekněte to vedoucímu party. Nic vám za to nehrozí:
platí ruční výkaz.

## Používání vlastního telefonu

[Doplnit: jestli je používání aplikace na soukromém telefonu dobrovolné, jestli
za něj náleží náhrada a co platí pro toho, kdo aplikaci používat nechce nebo
nemůže. Návrh pro zkoušku: účast je dobrovolná, kdo aplikaci nepoužívá, vede
jen ruční výkaz.]

## Vaše práva

Máte právo vědět, jaké údaje o vás evidujeme, žádat jejich opravu nebo výmaz
a vznést námitku proti zpracování. Obraťte se na [kontakt zaměstnavatele].
Stížnost můžete podat u Úřadu pro ochranu osobních údajů (uoou.gov.cz).

[Znění a výčet práv upraví právník podle zvoleného právního základu.]

---

## Otázky pro právníka

1. **Právní základ.** Evidence začátku a konce směny je povinnost
   zaměstnavatele (podle našeho čtení § 96 zákoníku práce; ověřit). Ověření
   polohy nad ni jde. Je správný základ oprávněný zájem a je potřeba balanční
   test?
2. **Kontrola zaměstnanců.** Spadá ověření polohy při zahájení pod § 316
   zákoníku práce (kontrolní mechanismy; ověřit)? Stačí k informování tento
   text a jak má být předán (podpis, prokazatelné seznámení)?
3. **Posouzení vlivu (DPIA).** Je potřeba kvůli práci s polohou zaměstnanců,
   i když se souřadnice neukládají?
4. **Soukromé telefony.** Lze používání aplikace na vlastním telefonu
   požadovat, nebo musí být dobrovolné? Náleží náhrada?
5. **Zpracovatelé.** Je potřeba zpracovatelská smlouva se Supabase a jak
   ošetřit, že jde o společnost z USA s daty v EU? Totéž pro Apple a Google
   u rozesílání aplikace.
6. **Doba uložení.** Jak dlouho smí být záznamy ze zkoušky uložené a jak
   dlouho v běžném provozu (vazba na dobu uchování evidence pracovní doby)?
7. **Využití údajů.** Lze údaje z aplikace po zkoušce použít jako podklad pro
   mzdy? Co musí být zaměstnancům řečeno předem?
8. **Poloha při ukončení.** Aplikace polohu při ukončení nezjišťuje ani
   neodesílá (rozhodnutí provozovatele z 19. 12. 2026: co nejméně údajů).
   Stačí ověření jen při zahájení, nebo ho zaměstnavatel potřebuje i při
   ukončení? Kdyby ano, je to nové zpracování a text se musí změnit předem.
9. **Role zaměstnavatele a provozovatele.** Kdo je správce a kdo zpracovatel,
   když aplikaci provozuje jiná osoba než zaměstnavatel?

## Technické podklady k tvrzením výše

| Tvrzení | Kde se dá ověřit |
|---|---|
| Souřadnice se neukládají | `supabase/migrations/20260618000000_init.sql`, funkce `start_tracking`: ukládá `within_geofence`, ne `p_lat` a `p_lon` |
| Poloha jen při stisku tlačítka | `app/lib/features/tracking/tracking_provider.dart`, `_getPosition()` se volá jen ze `startTracking` |
| Žádná poloha na pozadí | `AndroidManifest.xml` nemá `ACCESS_BACKGROUND_LOCATION`; `Info.plist` má jen `NSLocationWhenInUseUsageDescription` |
| Při ukončení se poloha nezjišťuje ani neposílá | `stopTrackingParams()` v témže souboru posílá jen číslo záznamu, hlídá to test v `app/test/widget_test.dart`; funkce `stop_tracking` parametry `p_lat` a `p_lon` nepoužívá |
| Kdo co vidí | pravidla RLS v `supabase/migrations/`, testy v `supabase/tests/database/` |
| Automatické ukončení po 12 hodinách | funkce `auto_stop_forgotten_entries`, test `auto_stop.test.sql` |
| Datové centrum v EU | region se volí při zakládání projektu, viz `docs/pilot-backend.md` |
