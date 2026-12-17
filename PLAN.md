# Proactiview — plan ciągłości i uzupełnienia wymagań

Stan sprawdzony: 17.12.2026. Repozytorium `/home/ubuntu/projekty/Proactiview`, gałąź `feat/meta-wearables-dat`, HEAD `35245fcca8d42544df244afafb009fd0f9c5d1e3` przed bieżącymi zmianami. Drzewo było czyste względem gałęzi na początku tej pracy; od tego czasu dokonano lokalnych, niezacommitowanych edycji opisanych poniżej. Android Meta/Standard assemble, unit testy i lint obu wariantów: BUILD SUCCESSFUL, Meta 0 issue, Standard 0. Nie jest to odbiór urządzeniowy.

## Bieżąca lista kontynuacji

- [x] inventory — inwentarz ekranów, opcji i reguł Android/iOS oraz osobna lista wymagań z wcześniejszych ustaleń; mapa przeniesienia i kryteria odbioru są w `docs/META_VENA_AI_UI_INVENTORY.md`.
- [x] contract — kontrakt dwukartowej nawigacji, pełnej mapy funkcji, Gemini/klucza, transkrypcji, Historii/Ulubionych, Autorów i Diagnostyki zapisano w `docs/META_VENA_AI_UI_CONTRACT.md`. Rozbieżność wskazanego przez użytkownika `info.screenreaders.vena` wobec obecnych identyfikatorów pozostaje jawnie otwarta; bez zmiany ID w ramach samego UI.
- [~] android — dodano wejścia Home i niezależne ekrany Autorzy/Diagnostyka; Meta ma maskowanie klucza z jawnym pokaż/ukryj. Dodano kopiowanie raportu diagnostycznego do schowka (wyłącznie status klucza, bez wartości, transkryptów i surowych błędów). Raport uwzględnia ostatni wynik testu Meta w bieżącej Activity. Naprawiono 14 lintowych ostrzeżeń: 13 błędnych tłumaczeń stałej nazwy `app_name` usunięto z wariantów językowych, a nieużywany zasób `app_full_name` usunięto. Ponowny build, testy jednostkowe i lint Meta/Standard przechodzą; odbiór urządzeniowy pozostaje.
- [~] ios — w `RootView.swift` wdrożono warunkowe dwie karty tylko dla bundle ID Meta, Pomoc/Autorzy/Diagnostykę oraz maskowanie klucza z akcją pokaż/ukryj. Testy statyczne przechodzą; brak Xcode na WSL uniemożliwia build iOS.
- [~] verify — zintegrowano tłumaczenia diagnostyki i pokaż/ukryj w 14 językach Android/Apple (w tym en/pl). Test kontraktu Vena AI: 11/11; iOS build contract: 21/21. Android `assembleMetaDebug`, `assembleStandardDebug`, oba unit testy i lint obu wariantów: BUILD SUCCESSFUL, Meta 0 issue, Standard 0. APK zawiera 21 zasobów diagnostyki/klucza oraz 5 zasobów eksportu w 14 konfiguracjach. iOS build/test oraz odbiór urządzeniowy pozostają niewykonane.
- [~] features — istniejące transkrypcje, Historia/Ulubione i bramkowanie ON/OFF zachowane; dodano maskowanie klucza, listę Autorów, statusy diagnostyczne oraz Androidowe kopiowanie raportu (kod i build, bez odbioru schowka na urządzeniu). Pełny test Gemini i samodzielne testy kamery telefonu/mikrofonu pozostają; nie deklarować połączenia bez rzeczywistej odpowiedzi klienta.

Weryfikacja inventory/contract: odczytano bieżący kod Android/iOS i powiązane wymagania z wcześniejszej rozmowy oraz `/PLAN.md`; odróżniono obecną funkcję od wymagania do zbudowania. Zmiany dokumentacji są lokalne i nie stanowią jeszcze odbioru UI/runtime.

## Zasady architektury i odbioru

1. Najpierw wspólne reguły i kontrakty zachowania; dopiero potem natywne adaptery Android/iOS. Nie zakładać wspólnego runtime. Uznawać logikę za wspólną dopiero po potwierdzeniu, że oba produkcyjne callery używają tych samych źródeł i testów bindingów.
2. Nie usuwać ani nie osłabiać testów dostępności w celu uzyskania zielonego CI. Dla każdej luki wymagany jest test kontraktowy/produkcyjny i weryfikacja rzeczywistego ekranu tam, gdzie możliwa.
3. Rozróżniać: kod, testy lokalne, build, artefakt, instalację i test na urządzeniu. Debug APK nie jest wydaniem. WSL nie ma Xcode; iOS wymaga macOS runnera.
4. Publikacja i workflow wymagają aktualnego zakresu zgody zapisanej w pełnym odczycie pamięci; chronić niezależne zmiany w worktree i istniejące instalacje na telefonie przed nadpisaniem podpisem.
5. Raport diagnostyczny kopiowany przez użytkownika nie może zawierać sekretów ani tokenów.

## Historyczne wymagania do rozliczenia

- Meta DAT: oddzielny, uczciwy status urządzenia wykrytego/dostępnego w DAT od aktywnego połączenia; nie nazywać „sparowanym”, jeśli API tego nie gwarantuje.
- Uruchamianie głosem: osobno sprawdzić dostępne publiczne API Meta/Android/iOS. Wymagano wywołania aplikacji, startu rozmowy oraz samodzielnie definiowanych komend uruchomienia i rozpoczęcia/kończenia rozmowy; nie obiecywać funkcji, której platforma nie udostępnia.
- Kamera: odrębne ustawienia jakości dla kamery telefonu i okularów, bez zmian limitu częstotliwości bez osobnego wymagania.
- Lokalny TTS: ustawienia muszą pokazywać rzeczywiście dostępne systemowe silniki/głosy i pozwalać wybrać ten faktycznie używany. Ustalenie z 15.12: Android TTS opcjonalny, domyślnie wyłączony, transkrypcja Gemini czytana lokalnie porcjami; awaria/brak głosu ma bezpieczny fallback. iOS ma już lokalny TTS Picker — sprawdzić rzeczywiste katalogi, persystencję i przepływ zamiast dublować.
- Historia: domyślnie ON; OFF zatrzymuje zapisy nowych transkryptów i ukrywa Historia/Ulubione, lecz nie usuwa archiwum. Potrzebny pełny test OFF→ON i trwałości.
- Diagnostyka: dostępny ekran testów kamery, mikrofonu, Meta, Gemini/połączenia oraz kopiowalny raport z wynikiem per test. Raport bez sekretów. Każdy test musi także odczytać wymagane dla danej ścieżki uprawnienia systemowe i zgody platformy, wykazać status osobno dla każdego (przyznane, nieprzyznane, nie sprawdzono, niedostępne/nie dotyczy) i nie uznać testu za gotowy, jeśli wymagane uprawnienie nie zostało potwierdzone. Nie żądać zgód dla uprawnień niewymaganych przez bieżącą funkcję.
- Autorzy: osobny przycisk/ekran Autorzy z listą trzech osób; zachować attribution Pauliny Gajoch, Tadeusza Rogowskiego/Ray-Ban Meta (kontakt zatwierdzony: screenreaders@gmail.com), Kazimierza Parzycha; potwierdzić dokładne dane w historii i zachować link.
- Parytet: oczekiwano równoważnych funkcji i dostarczonych APK/IPA, ale nie kosztem fałszywego deklarowania równoważności. Wymagane osobne macierze platform i testy.

## Priorytety i kryteria odbioru

### P0 — wspólna mapa wymagań i rzeczywistego kodu (inventory/contract: dokumenty gotowe; call graph i testy pozostają)
- Odtworzyć pełną historię od początku projektu i zebrać wszystkie wymagania użytkownika oraz późniejsze korekty.
- Sprawdzić build manifests i produkcyjne call graphy Android/iOS; zidentyfikować wspólne reguły, skopiowane implementacje i różnice platformowe.
- Wynik inventory: `docs/META_VENA_AI_UI_INVENTORY.md` zawiera ekrany/opcje i reguły obu platform, mapę przeniesienia, wymagania wcześniejsze oraz luki. Kontrakt docelowego zachowania jest w `docs/META_VENA_AI_UI_CONTRACT.md`. Szczegółowa macierz produkcyjnych callerów/testów i jej odbiór pozostają do wykonania; nie uznawać testów fixture za wspólną implementację.

### P1 — CI i dostępność iOS
- [ ] Naprawić kontrolki dostępności w iOS wg run `49984551736`; zachować audyt systemowy i odczytać `.xcresult` jeśli dostępny. W kodzie usunięto jawny limit `.dynamicTypeSize(...DynamicTypeSize.accessibility5)` z pustego stanu Historii/Ulubionych; wynik audytu iOS po zmianie nieodebrany, bo WSL nie ma Xcode, a zachowany `.xcresult` nie wskazuje kontrolki.
- [ ] Wzmocnić `testGlowneEkranyPrzyNajwiekszymRozmiarzeTekstu`: aktualnie używa argumentu uruchomienia do kategorii tekstu, lecz nie asertuje faktycznej skali ani rozmiaru etykiet w historii; testowana jest głównie osiągalność kontrolek ekranu głównego. Aktualny przegląd static wskazuje też `.fixedSize(horizontal: false, vertical: true)` na etykiecie pustego stanu, co nie ogranicza wzrostu tekstu; pozostałych ręcznych rozmiarów (`.caption`, `.footnote`) nie potwierdzono jako źródła błędu bez runtime iOS.
- [ ] Dopiero potem wykonać dozwolony pojedynczy push i workflow; ograniczenie zgody: jeden publiczny push do gałęzi, wielokrotne workflow do poprawności, bez dodatkowo płatnych minut, bez podpisywania IPA/sklepu/instalacji. Push/workflow wstrzymane do rozdzielenia zmian od niezwiązanych 62 wpisów worktree i potwierdzenia, że macOS runner mieści się w wybranym bezpłatnym limicie GitHub Actions.
- [ ] Zachować osobną usterkę `testGlowneEkranyMajaDostepneKontrolki`: run `49984551736`, `AccessibilityAuditTests.swift:46`, po odnalezieniu `history.empty` właściwość `.value` była pusta mimo poprawnej etykiety AX; nie kasować warunku bez zastąpienia go właściwą asercją. Asercja `.isHittable` i wysokość ramki >=44 dodane jako kandydat, jeszcze nie uruchomione na iOS.
- [ ] Zachować osobno nieprzypisany do kontrolki systemowy błąd audytu: `testSystemowyAudytDostepnosci`, `AccessibilityAuditTests.swift:51`, Dynamic Type font sizes partially unsupported. Log/xcresult nie zawierają identyfikatora elementu ani rekomendacji; usunięcie ograniczenia `.accessibility5` jest kandydatem, nie potwierdzoną naprawą.


- Inwentaryzować istniejące diagnozy na obu platformach; uzupełnić brakujące testy i kopiowanie raportu.
- Kryterium: statusy dla poszczególnych prób, kontrola redakcji sekretów, test wygenerowanego raportu i jego kopiowania na każdej platformie.

### P1 — lokalne głosy i silniki TTS
- Android: naprawić katalog systemowych silników i głosów, wybór i zapis, integrację z syntezą.
- iOS: zweryfikować picker, dostępność głosów, zapis, zmianę głosu i odczyt przez właściwy engine.
- Kryterium: wybór UI odczytany po ponownym otwarciu, rzeczywiście użyty przez syntezę; osobno opisać test offline/urządzeniowy.

### P1 — skróty głosowe oraz ograniczenia API
- Odtworzyć dokładny wymóg historii. Zbadać oficjalne API DAT/Android/iOS. Wdrożyć dostępne skróty/komendy do uruchomienia, rozpoczęcia i zakończenia rozmowy.
- Kryterium: każdy skrót ma wykazany trigger, przejście do aplikacji/rozmowy, potwierdzenie dostępne dla czytnika i test. Jeśli platforma blokuje start aplikacji z komendą Meta, opisać blokadę i działającą alternatywę.

### P2 — Autorzy i pełne funkcje wspólne
- Potwierdzić, czy wymagane jest osobne wejście „Autorzy” na obu platformach oraz dokładny tekst/listę.
- Kryterium: przycisk dostępny w nawigacji, osobna lista trzech autorów, czytelne linki i brak wymyślonych danych kontaktowych.

### P2 — testy równoważności i wydania
- Android: lint, testy wszystkich wariantów, assemble i instalacja QA bez nadpisywania innych pakietów.
- iOS: macOS workflow po zgodzie, testy UI i archiwizacja IPA.
- Telefon/okulary: testy mikrofonu, kamery, Gemini i DAT raportować odrębnie; obecny potwierdzony smoke test Samsung obejmował tylko uruchomienie QA i brak widocznego crasha, nie E2E.
- Kryterium: manifest artefaktów/hashy, wersje, identyfikatory pakietów, wyniki na urządzeniu i jawne ograniczenia; dostawa obu platform tylko po weryfikacji.

## Stan potwierdzony i blokady

- Android: `assembleMetaDebug`, `assembleStandardDebug`, `testMetaDebugUnitTest`, `testStandardDebugUnitTest`, `lintMetaDebug`, `lintStandardDebug` — BUILD SUCCESSFUL, Meta lint 0 issue, Standard 0. Naprawiono przyczynę poprzednich 14 ostrzeżeń: 13 błędnych override'ów stałej nazwy `app_name` usunięto z wariantów językowych, a nieużywaną `app_full_name` usunięto z zasobu. Ostatnie wykonanie kontraktu Vena AI: poprawki są w toku, powtórzyć test po edycji. Odczyt APK potwierdził label Meta `Vena AI`, Standard `Proactiview`. Zachowano placeholder `%1$s` w diagnostics_api_key we wszystkich językach.
- Dodatkowo usunięto deprecacje DSL z `app/build.gradle` i `meta-wearables/build.gradle`; świeży `./gradlew help --warning-mode all` bez warningów, pełny assemble/test/lint zakończył się sukcesem, oba raporty lint 0 issue. Kontrakty Android 11/11 i iOS 21/21, `git diff --check` bez błędów.
- W iOS usunięto `.dynamicTypeSize(...DynamicTypeSize.accessibility5)` z pustego widoku Historii/Ulubionych; do testu dodano widoczność i wysokość AX. To kandydat poprawki po statycznym wykryciu jawnego limitu; nie odczytano jeszcze zielonego XCTest/audytu po zmianie. Historia bieżącego audytu ogłaszała tylko ogólny `Dynamic Type font sizes are partially unsupported` i nie identyfikuje kontrolki; potwierdzono to analizą zachowanego artefaktu.
- iOS nie ma w WSL lokalnego Xcode/xcodebuild. Run `49984551736` nie wygenerował IPA z powodu nieudanych UI tests; artefakt szczegółów XCTest znajduje się w `/home/ubuntu/.hermes/cache/scratch/proactiview-run-49984551736-details/`.
- Samsung: QA app uruchomiona w ograniczonym smoke teście, bez dowodu działania rozmowy, kamery, mikrofonu, Gemini ani okularów.
- W tej pracy zmieniono lokalnie kod Android/iOS, zasoby, kontrakty/testy i plan. Użytkownik zatwierdził push i jeden workflow; nie traktować tej zgody jako potwierdzenia ich wykonania. Plan nie jest dowodem odbioru UI/runtime.
