# Pilot: jedna parta, čtyři týdny

Postup pro první ostrý provoz PMTrackeru: jedna parta do deseti lidí měří čas
v appce čtyři týdny a vedle toho dál píše výkaz ručně. Každý týden se obojí
porovná.

Pilot odpovídá na dvě otázky:

1. Sedí hodiny z appky s ručním výkazem?
2. Používají ji lidé bez cizí pomoci?

Prahy v kapitole „Vyhodnocení“ jsou **návrh**. Potvrdí je vlastník pilotu, než
pilot začne.

## Role

| Role | Kdo | Co dělá |
|---|---|---|
| Vedoucí pilotu | člověk s přístupem k backendu | zakládá účty, pouští týdenní kontrolu, porovnává, vyhodnocuje |
| Vedoucí party | role `manager` v appce | předá hesla, vede ruční výkaz jako dosud, hlásí potíže |
| Člen party | role `member` | spouští a ukončuje měření |

## Pravidla pilotu

- **Ruční výkaz platí.** Mzdy se celé čtyři týdny počítají z něj. Hodiny
  z appky se do mezd ani do hodnocení lidí nepoužijí.
- Ruční výkaz se vede stejně jako před pilotem. Nikdo ho neopisuje z appky.
- Lidé předem dostanou informaci, co appka ověřuje
  (`docs/pilot-informace-pro-zamestnance.md`, po kontrole právníkem).
- Kdo appku používat nechce nebo nemůže, píše jen ruční výkaz.

## Co appka v pilotu umí a co ne

Umí:

- přihlášení e-mailem a heslem, které vydá vedoucí pilotu;
- zahájit a ukončit měření na přiřazené zakázce; při zahájení server ověří, že
  je člověk v okruhu zakázky;
- zahájit mimo místo po zadání důvodu; záznam je označený a důvod vidí vedoucí;
- vedoucí vidí svou partu a přehled hodin;
- zapomenuté měření se po 12 hodinách samo ukončí a označí;
- vedoucí a správce si v Reportech stáhnou výkaz období jako CSV (tlačítko
  sdílení vpravo nahoře);
- vedoucí založí zakázku s místem (šířka a délka) a v detailu zakázky k ní
  přiřadí lidi.

Neumí:

- **Bez signálu nejde měření zahájit ani ukončit.** Nic se neodloží na později.
  Appka to řekne větou („Nejste připojeni k internetu. Měření se nezahájilo…“).
- Opravit nebo dopsat záznam. Chyba se řeší v porovnání, ne v appce.
- Odebrat člověka ze zakázky a hromadně založit lidi. Rozpis na začátku dělá
  vedoucí pilotu ze souborů CSV.
- Registraci, pozvánky a obnovu hesla e-mailem.

## Před pilotem

- [ ] Backend je postavený podle `docs/pilot-backend.md` a kontrola nevrací
      `CHYBA`.
- [ ] Informaci pro zaměstnance zkontroloval právník a lidé ji dostali.
- [ ] `lide.csv` a `zakazky.csv` jsou vyplněné podle šablon ve
      `scripts/templates/`. Každá zakázka má souřadnice.
- [ ] Okruh zakázky je ověřený na místě: z nejvzdálenějšího rohu stavby jde
      měření zahájit bez zadání důvodu. Uvnitř budov bývá poloha nepřesná;
      začni na 200 m a zmenšuj až podle zkušenosti.
- [ ] Parta má vlastní skupiny testerů: ve Firebase vlastní skupinu,
      v TestFlightu externí skupinu (`docs/release.md`, „Kdo build dostane“).
- [ ] Všichni mají v telefonu build vydaný proti pilotnímu projektu (iPhone
      přes TestFlight, Android přes Firebase App Distribution) a povolenou
      polohu „při používání aplikace“.
- [ ] Vlastník pilotu potvrdil prahy z kapitoly „Vyhodnocení“.
- [ ] Je určený den a hodina týdenního porovnání.

## První den

Půl hodiny s celou partou na stavbě:

1. Každý se přihlásí svým heslem.
2. Každý zahájí měření na zakázce, počká minutu a ukončí ho.
3. Vedoucí pilotu pustí tabulku z kroku 2 týdenního postupu. Musí v ní být
   řádek za každého člověka.
4. Řekni lidem tři věci:
   - Zahaj při příchodu, ukonči při odchodu. Přestávku neřeš, pokud vlastník
     pilotu neurčí jinak (viz „Přestávky“).
   - Když to nejde (není signál, appka hlásí chybu), napiš si čas na papír
     a řekni to vedoucímu party. Nezkoušej to desetkrát.
   - Když zapomeneš ukončit, řekni to vedoucímu party. Appka měření po
     12 hodinách ukončí sama a záznam označí.

## Každý den

Vedoucí party vede deník potíží. Stačí řádek: datum, kdo, co se stalo.

| Datum | Kdo | Co se stalo | Druh |
|---|---|---|---|
| | | | bez signálu / zapomněl zahájit / zapomněl ukončit / mimo místo / chyba appky / jiné |

## Každý týden

Dělá vedoucí pilotu, v pondělí za minulý týden. Příkazy se pouští z repa
s nalinkovaným pilotním projektem (`docs/pilot-backend.md`, krok 3).

**1. Kontrola backendu**

```bash
supabase db query --linked -f supabase/checks/pilot_backend.sql
```

Žádný řádek nesmí mít stav `CHYBA`.

**2. Hodiny po lidech a dnech**

```bash
mkdir -p run
supabase db query --linked -o csv -f supabase/checks/pilot_days.sql > run/dny-$(date +%F).csv
```

Tabulka má řádek za člověka a den: hodiny, počet záznamů, kolik jich bylo mimo
místo, kolik ukončených automaticky a kolik jich ještě běží. Záznam patří ke
dni, kdy začal. Soubor má čárky jako oddělovač a kódování UTF-8: do Excelu ho
načti přes Data → Z textu/CSV.

**3. Porovnání s ručním výkazem**

Do tabulky člověk × den dej vedle sebe hodiny z ručního výkazu a z appky.
Každý rozdíl nad 15 minut zařaď:

| Druh rozdílu | Jak se pozná |
|---|---|
| bez signálu | je v deníku potíží; v appce chybí záznam nebo je delší |
| zapomněl zahájit | v appce chybí záznam nebo začíná pozdě |
| zapomněl ukončit | záznam je ukončený automaticky a má zhruba 12 hodin |
| přestávka | appka má o přestávku víc než ruční výkaz, každý den stejně |
| jiné místo | záznam je mimo místo a má důvod |
| chyba appky | je v deníku potíží a nejde vysvětlit jinak |
| chyba ručního výkazu | appka sedí s tím, co si lidé pamatují |

**4. Záloha**

```bash
mkdir -p run/backup
supabase db dump --linked --data-only --use-copy --schema public,auth \
     -f run/backup/data-$(date +%F).sql
```

**5. Tři otázky vedoucímu party**

- Kolikrát jsi tento týden někomu s appkou pomáhal?
- Co lidi zdržuje nebo štve?
- Věříš číslům z appky víc, nebo míň než minulý týden?

## Přestávky

Appka měří čas od zahájení do ukončení bez přerušení. Ruční výkaz přestávku
na jídlo většinou odečítá. Vlastník pilotu před začátkem určí jedno z toho:

- **a) Přestávka se v appce neřeší** (doporučeno pro pilot). V porovnání se od
  hodin z appky odečte stejná přestávka jako v ručním výkazu.
- **b) Lidé měření na přestávku ukončí a po ní znovu zahájí.** Přesnější, ale
  dvakrát víc kroků a dvakrát víc zapomenutí.

## Vyhodnocení

Hodnotí se třetí a čtvrtý týden. První dva jsou na zaučení.

| Co | Jak se počítá | Návrh prahu |
|---|---|---|
| Pokrytí | podíl dnů z ručního výkazu, které mají záznam v appce | aspoň 90 % |
| Shoda | podíl dnů s rozdílem do 15 minut po odečtení přestávky | aspoň 85 % |
| Týdenní součet | rozdíl týdenních hodin člověka mezi appkou a výkazem | do 3 % |
| Mimo místo | podíl záznamů zahájených mimo místo | do 10 %, každý s důvodem |
| Automaticky ukončené | podíl záznamů ukončených automaticky | do 5 % |
| Pomoc | kolikrát za týden musel zasáhnout vedoucí pilotu | nejvýš jednou |

Výsledek je jedno ze tří rozhodnutí:

- **Pokračovat:** prahy jsou splněné. Další krok je rozšíření na další partu.
- **Opravit a zopakovat:** prahy nesplněné z důvodu, který jde opravit
  (signál, přestávky, velikost okruhu). Sepiš, co se změní, a dej další dva týdny.
- **Zastavit:** lidé appku nepoužívají nebo čísla nejdou vysvětlit.

K vyhodnocení patří i rozdíly podle druhu z týdenních porovnání: ukazují, co
opravit jako první.

## Potíže a co s nimi

| Potíž | Co udělat |
|---|---|
| Zapomenuté heslo | `node --env-file=.env.pilot scripts/setup-company.mjs --reset-password <e-mail>`; nové heslo je v souboru v `run/` |
| „Nejste přiřazeni k žádné aktivní zakázce“ | doplň zakázku člověku v `lide.csv` a pusť `setup-company.mjs` znovu |
| Na stavbě chce appka důvod (dialog „Mimo geofence“) | zkontroluj souřadnice a okruh v `zakazky.csv`, oprav a pusť `setup-company.mjs` znovu |
| „Měření už běží. Nejdřív ho ukončete.“ | měření běží; ukončit a zahájit znovu |
| „Nejste připojeni k internetu…“ | není signál; čas na papír, zkusit později |
| „Polohu se nepodařilo zjistit…“ | telefon do 20 sekund nenašel polohu; vyjít ven nebo k oknu a zkusit znovu |
| Měření běží přes noc | po 12 hodinách se ukončí samo; v porovnání ho oprav podle ručního výkazu |
| Nový člověk v partě | přidej řádek do `lide.csv` a pusť `setup-company.mjs` znovu |
| Člověk skončil | odeber účet v dashboardu (Authentication → Users); záznamy zůstanou |
| Nová stavba | přidej řádek do `zakazky.csv`, lidem doplň kód zakázky, pusť `setup-company.mjs` znovu |

Běžné hlášky jsou česky. Méně častá chyba serveru se ukáže jako „Server
požadavek odmítl:“ a anglický text; ten opiš do deníku potíží.

## Po pilotu

- Sepiš vyhodnocení: tabulka prahů, rozdíly podle druhu, odpovědi vedoucího
  party, rozhodnutí.
- S daty nalož podle informace pro zaměstnance (doba uložení).
- Backend ukliď podle `docs/pilot-backend.md`, kapitola „Po pilotu“.
