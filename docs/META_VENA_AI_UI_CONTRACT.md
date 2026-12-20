# Proactiview Meta → Vena AI: kontrakt zachowania UI

Status: lokalny kontrakt roboczy, 17.12.2026. Zakres: wyłącznie wariant Meta w repozytorium `/home/ubuntu/projekty/Proactiview`. Nie jest to dowód wdrożenia ani odbioru. Inwentarz stanu zastanego: `docs/META_VENA_AI_UI_INVENTORY.md`.

## Tożsamość produktu

- Krótka nazwa UI: `Vena AI`.
- Pełne rozwinięcie: `Virtual Eyes, Narrating Assistant` — bez dopisywania „AI” do rozwinięcia.
- Zmiana nazwy i nawigacji dotyczy Android Meta i iOS Meta. Zachowany target macOS nie jest wariantem mobilnym.
- Android Meta/iOS Meta używają `info.screenreaders.vena`; zmiana package/bundle ID oznacza nową tożsamość instalacji, nie aktualizację pod starym ID.

## Główna nawigacja

- Główne okno ma dokładnie dwie karty: `Vena AI` oraz `Ustawienia`.
- Karta `Vena AI` jest domyślną kartą po uruchomieniu, o ile wymagana ścieżka pierwszego uruchomienia nie kieruje do konfiguracji klucza.
- Rozmowa aktywna pozostaje natywnym ekranem potomnym. Jej kontrolki i przepływy nie są zastępowane zawartością kart.
- Karta `Ustawienia` pokazuje sekcje i istniejące opcje opisane niżej. Przejście między kartami nie może odrzucać niezapisanych zmian ani resetować bieżącego połączenia.
- Podstrony (Pomoc, Historia, Autorzy, Diagnostyka, podgląd transkryptu i „Co nowego”) mają dostępny nagłówek, jednoznaczną akcję Wstecz/nawigację natywną i logiczne przywrócenie fokusu. Przycisk Pomoc pozostaje dostępny bezpośrednio z karty `Vena AI`.
- TalkBack/VoiceOver mają otrzymać nazwę i rolę każdej karty, stan wybrania, kolejność przewidywalną klawiaturą/gestami oraz brak pułapek fokusu. Sama zmiana koloru lub położenia nie może być jedynym sygnałem.

## Mapa funkcji: wymaganie → miejsce docelowe → reguła

### Karta `Vena AI`

- Marka/nagłówek: wyświetla `Vena AI`; pełne rozwinięcie może być podtytułem/informacją o aplikacji, ale nie zastępuje krótkiej nazwy karty.
- Start rozmowy: zachowuje dotychczasowy warunek obecności klucza i istniejący komunikat/ścieżkę konfiguracji, jeśli klucza brakuje.
- Historia i Ulubione: widoczne i dostępne tylko wtedy, gdy zapisywanie transkrypcji jest włączone. OFF blokuje tworzenie nowych zapisów i wejście do obu widoków, ale nie kasuje istniejącego archiwum. Po ponownym ON zachowane rozmowy wracają. Zapisany transkrypt można udostępnić z ekranu szczegółów przez natywny panel udostępniania; udostępniana treść zawiera tytuł, role mówców i wpisy w oryginalnej kolejności, bez ustawień ani klucza API.
- Pomoc: bezpośrednie wejście z tej karty; zachować istniejącą treść Androida i udostępnić równoważny ekran iOS Meta. Pomoc ma opisywać faktyczne działanie, nie obiecywać funkcji niedostępnych dla platformy.
- Autorzy: osobny ekran i przycisk. Zachować trzy zatwierdzone atrybucje, bez wymyślania brakujących danych; e-maile są linkami z nazwami dostępnymi dla czytnika.
- Diagnostyka i testy: osobny ekran z możliwością uruchomienia pojedynczych testów i skopiowania zredagowanego raportu. Przejście z innej sekcji nie może wywoływać niezamówionych uprawnień ani zmieniać ustawień.
- „Co nowego”: zachować istniejącą treść i sposób nawigacji.
- Informacja o aktualizacji: nie przedstawiać jako działającej kontroli/pobrania, dopóki `ReleaseUpdater` pozostaje wyłączony. Brak źródła lub zaufanego kanału nie może być opisany jako sukces aktualizacji.

### Ekran rozmowy

- Zachować wszystkie istniejące akcje i warunki: start/koniec, mikrofon, kamera, zmiana źródła obrazu, światło, zdjęcie, tekstowe wysłanie wiadomości, menu dodatkowych akcji, live transcript, TTS, gest potrząśnięcia i platformowe skróty. Na iOS formularz tekstowy jest dostępny podczas połączenia, wysyła tekst przez Gemini Live, pauzuje aktywną kamerę na czas redagowania i przywraca ją po zamknięciu; wpis trafia do historii wyłącznie zgodnie z ustawieniem zapisu transkrypcji.
- Zachować bieżące uprawnienia żądane przy użyciu danej funkcji; nie prosić o wszystkie zgody przy starcie.
- Status „klucz zapisany” jest odrębny od statusu „Gemini połączone”. Połączenie potwierdza tylko rzeczywista odpowiedź produkcyjnego klienta.
- Sterowanie ekranem/udostępnianie pozostaje tylko na platformie, która je obecnie obsługuje.

### Karta `Ustawienia`

- `Modele i klucze`: zachować konfigurację Google Gemini, klucz API, link do jego pozyskania i bieżące operacje. Repozytorium Proactiview nie zawiera lokalnego menedżera Gemma/Whisper; nie dodawać ani nie przenosić ich z innego projektu. Klucz wyświetlać jako pole tajne z jawną, dostępną akcją pokaż/ukryj. Zachować Android Keystore + AES/GCM i iOS Keychain. Nigdy nie umieszczać sekretu w logach, raporcie diagnostycznym, transkrypcji ani zwykłej reprezentacji obiektu.
- `Mowa i język`: zachować język instrukcji, edytor instrukcji, reset do domyślnej, osobne drafty językowe, wybór i podgląd głosu Gemini, katalog lokalnych głosów systemowych i lokalny TTS. Lokalny TTS zachowuje ustawienie domyślne OFF; katalog głosów odzwierciedla realnie zainstalowane silniki/głosy, a brak głosu ma bezpieczny fallback.
- `Transkrypcje i prywatność`: przełącznik zapisu domyślnie ON; OFF zatrzymuje nowe zapisy, ukrywa historię i ulubione, nie usuwa archiwum. Nie włączać odczytywania prywatnych transkryptów w raporcie diagnostycznym.
- `Integracje Meta`: zachować rejestrację/wyrejestrowanie z potwierdzeniem, stan rejestracji, obecność/wykrycie, aktywne połączenie, test klatki/strumienia, jawne żądanie zgody kamery oraz wybór automatycznego źródła. Wykrycie urządzenia jest odrębne od aktywnego łącza. Test klatki nie wysyła jej do Gemini, chyba że osobne, jawne działanie użytkownika rozpocznie rozmowę.
- `Kamera i zdjęcia`: osobna jakość kamery telefonu i Meta (LOW/MEDIUM/HIGH); zachować nazwy przyjazne, datę, katalog, picker, powrót do katalogu domyślnego, lampę i istniejące akcje zdjęć. Zachować działanie zapisu zdjęcia i dostęp do katalogu.
- `Dźwięk i gesty`: zachować ochronę echa, potrząśnięcie ON/OFF z obecną wartością domyślną, poziomy czułości i wyłączenie wyboru czułości, gdy gest jest OFF.
- `Skróty`: zachować skrót rozmowy i zachowanie platformowe. Globalne skróty klawiaturowe pozostają wyłącznie na macOS; nie symulować ich na iOS/Android.
- `Dane i kopie`: zachować import/eksport JSON, walidację wersji, treść archiwum, potwierdzenia, opcję eksportu klucza oraz jej platformową wartość domyślną i ostrzeżenia (Android zaznacza tę opcję domyślnie, iOS nie). Nie zmieniać tej różnicy bez osobnego wymagania.
- `O aplikacji`: zachować wersję, autorów/kontakt w dotychczasowym zakresie, billing i informacje licencyjne. Dane i linki autorów muszą pochodzić ze sprawdzonego źródła.
- Sposób zapisu ustawień pozostaje platformowy: Android ma jawny Zapisz i ochronę niezapisanych zmian; iOS zapisuje automatycznie zgodnie z obecnym `AppModel`/`AppSettingsStore`. Przeniesienie do nowych sekcji nie może po cichu zmienić semantyki zapisu.

## Kontrakt diagnostyki

- Każdy test ma nazwę, cel, czas uruchomienia, aktualny stan, wynik i opis kolejnego kroku. Wymagane stany: `nie uruchomiono`, `w toku`, `sukces`, `błąd`, `wymaga uprawnienia`, `niedostępne`, `nie dotyczy`.
- Rozdzielne pozycje: mikrofon/systemowe pozwolenie, kamera telefonu/pozwolenie, Meta DAT/rejestracja i połączenie, pobranie klatki testowej, Gemini/odpowiedź klienta. Brak SDK/API jest `niedostępne` albo `nie dotyczy`, nie `sukces`.
- Przed testem sprawdzić, czy wymagane uprawnienie jest przyznane. Nie inicjować zgody systemowej automatycznie z wejścia na ekran diagnostyki; użytkownik uruchamia konkretny test, a potem może świadomie przejść do żądania zgody.
- Raport do schowka zawiera wyłącznie wersję, platformę, czasy/statusy testów i zredagowane błędy. Bez kluczy, tokenów, adresów prywatnych, treści rozmów i danych zdjęć.
- Test Gemini może otrzymać status sukcesu dopiero po autentycznej odpowiedzi z klienta. Sam klucz, poprawny format, zapis do Keychain/Keystore lub otwarty socket nie wystarcza.

## Kryteria akceptacji

- Każda pozycja z `META_VENA_AI_UI_INVENTORY.md` ma jawne miejsce docelowe albo oznaczenie platformowej różnicy/braku API; żadna istniejąca akcja nie znika przy zmianie nawigacji.
- Android Standard pozostaje funkcjonalnie i wizualnie bez zmian; wszystkie nowe wejścia/widoki są ograniczone do flavor Meta.
- iOS Meta otrzymuje analogiczną nawigację i zachowuje macOS/Standard bez zmian. Udowodnić warunek platformowy w kodzie i testach.
- Historia przechodzi testy ON→zapis→OFF→brak nowych zapisów i brak wejścia→ON→stare archiwum nadal dostępne.
- Pole klucza jest maskowane, odsłaniane wyłącznie świadomą akcją dostępną dla czytnika; testy potwierdzają brak sekretu w raporcie/logach/transkryptach.
- Diagnostyka rozróżnia każdy status i każde wymagane pozwolenie; kontrolny brak uprawnienia nie może być zaliczony jako sukces.
- TalkBack/VoiceOver odczytują nazwę, rolę, stan i wynik. Testy klawiatury oraz czytnika pokrywają obie karty, każdą podstronę, modalne potwierdzenia i powrót fokusu.
- Android: testy/lint/build Standard i Meta wykonane po zamrożeniu zmian. iOS: testy/build na macOS runnerze; WSL nie ma `xcodebuild`. Nie uruchamiać Actions bez zgody.
- Oddzielać wyniki statycznych testów źródeł, jednostkowych, buildów, instalacji, testu urządzeniowego oraz aktywnej rozmowy/okularów. Każdy brak pomiaru pozostaje jawny.

## Otwarte punkty

1. Identyfikator `info.screenreaders.vena` skonfigurowano dla Android Meta i iOS Meta w kandydacie build 9; pełny odbiór Android/iOS, iOS SDK build oraz rejestracja Apple pozostają do potwierdzenia.
2. Zakres i dostępność zewnętrznych głosowych komend uruchomienia aplikacji/rozmowy na Meta DAT, Android i iOS; wymaga odczytu oficjalnych API i rzeczywistego testu.
3. Pełne testy urządzeniowe iOS/Android oraz Meta glasses; kod i build lokalny nie dowodzą działania tych przepływów.
