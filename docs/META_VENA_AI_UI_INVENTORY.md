# Proactiview Meta → Vena AI: mapa interfejsu i kontrakt odbioru

Stan bazowy: 17.12.2026, repozytorium `/home/ubuntu/projekty/Proactiview`, gałąź `feat/meta-wearables-dat`. Dokument dotyczy wariantu Meta; nie zmienia założeń o aplikacji Standard ani macOS.

## Tożsamość i granice zmian

- Nowa nazwa widoczna dla wariantu Meta: `Vena AI`; pełna nazwa: `Virtual Eyes, Narrating Assistant`.
- Android Meta: bazowy applicationId `info.screenreaders.vena`; `versionName` wynika z `0.1.0`, build `10` i suffixu `-meta-test`; versionCode `31`.
- iOS Meta: bundle ID `info.screenreaders.vena` w Debug i Release, wersja `0.1.0`, build `10`.
- W stanie bazowym 17.12 użytkownik wcześniej wskazał przyszły identyfikator `info.screenreaders.vena`, ale nie został wdrożony. Decyzję o migracji potwierdził ponownie 18.12; lokalna konfiguracja kandydata jest już zmieniona. Zmiana package/bundle ID oznacza nową tożsamość instalacji, nie aktualizację pod starym ID; warianty DAT pozostają bez zmian. Etykieta `Proactiview` pozostaje bez zmian w aplikacji Standard/macOS.
- Android używa wspólnego `MainActivity` dla flavorów; nowa nawigacja i marka muszą być jawnie warunkowane flavor `meta`. iOS współdzieli `RootView`; nowe zachowanie musi być ograniczone do bundle ID wariantu Meta.

## Inwentarz stanu zastanego

### Android (`MainActivity.java`)

Ekrany i wejścia:

- Strona startowa: `showHome`. Uruchomienie rozmowy jest dostępne po zapisaniu klucza. Przy włączonym zapisie transkrypcji są wejścia Historia i Ulubione. Są też Ustawienia, informacja o aktualizacji i Pomoc.
- Pomoc: `showHelp`; obejmuje wskazówki mobilne, gest potrząśnięcia, akcje Historii/Ulubionych, dodatkowe sterowanie rozmową i przykładowe komendy głosowe. Prowadzi też do „Co nowego”.
- Ustawienia: `showSettings`; zawiera klucz Gemini (edycja, wklejenie, usunięcie), instrukcję systemową z resetem, język instrukcji, głos, lokalny TTS i katalog/ustawienia głosu, zapis transkrypcji, konfigurację Meta DAT, jakość kamer telefonu i okularów, ochronę echa, gest potrząśnięcia i czułość, billing, skrót rozmowy, nazewnictwo i katalog zdjęć, import/eksport kopii z opcją klucza, zapis zmian i wersję aplikacji.
- Ustawienia wymagają jawnego zapisu i chronią przed utratą niezapisanych zmian. Historia OFF ukrywa wejścia i blokuje otwarcie widoku; polityka domyślnie jest ON.
- Sekcja Meta: rejestracja i jej status, status wykrycia/połączenia, test strumienia kamery zwracający wynik, osobne żądanie zgody na kamerę, wyrejestrowanie i automatyczny wybór źródła obrazu. Test odbiera jedną klatkę i nie wysyła jej do Gemini.
- Historia/Ulubione: otwarcie transkryptu, wznowienie rozmowy, udostępnienie, zmiana nazwy, dodanie/usunięcie ulubionego, usunięcie i wybór wielu pozycji.
- Rozmowa: stan połączenia, mikrofon, kamera, lampa, zdjęcie, udostępnianie ekranu, panel transkrypcji, menu dodatkowych akcji, wpisanie i wysłanie wiadomości, komendy głosowe, lokalny TTS oraz gest wstrzymania/wejścia kamery i mikrofonu.
- Autorzy są obecnie tekstem w stopce Ustawień: Paulina Gajoch z adresem e-mail oraz Tadeusz Rogowski/Ray-Ban Meta z `screenreaders@gmail.com`. Brakuje Kazimierza Parzycha i oddzielnego wejścia/ekranu Autorzy.

Klucz jest szyfrowany AES/GCM; klucz AES jest w Android Keystore, a szyfrogram i IV w prywatnych preferencjach aplikacji. Implementacja jest w `ApiKeyStore.java`. Klient Gemini Live istnieje w kodzie; samo zapisanie klucza nie dowodzi połączenia.

### iOS (`RootView.swift`, `AppModel.swift`)

- Ekran główny ma rozpoczęcie rozmowy, Historię i Ulubione warunkowane `conversationTranscriptionEnabled`, oraz Ustawienia. Nie ma przycisku Pomoc ani dwóch zakładek.
- Ustawienia mają sekcje API/key, rozmowa (język, instrukcja, głos, transkrypcja, echo, lokalny TTS), kamerę, Meta DAT, gesty, dane/kopie, billing i informacje o autorach.
- Historia zawiera transkrypt, kontynuowanie rozmowy, zmianę nazwy, ulubione, akcje dostępności, usuwanie pojedyncze i grupowe. Wyłączenie transkrypcji ukrywa wejścia; nie jest poleceniem kasowania archiwum.
- Sekcja Meta DAT obejmuje rejestrację, stan połączenia i wykrycia, test odbioru jednej klatki, zgodę na kamerę oraz komunikat wyniku per test. Obecny test nie wysyła obrazu do Gemini.
- Rozmowa obsługuje start/koniec, mikrofon, kamerę, źródło Meta, zdjęcia, ekran (tam, gdzie platforma pozwala), transkrypcję, lokalny TTS i stan połączenia.
- Klucz jest przechowywany w Keychain (`APIKeyStore.swift`); klient Gemini Live używa WebSocket (`GeminiLiveTransport.swift`). Pole ustawień należy wyświetlać jako pole tajne, nie jako jawny tekst.
- iOS ma już listę trzech autorów w Ustawieniach: Paulina Gajoch, Tadeusz Rogowski/Ray-Ban Meta i Kazimierz Parzych. Brakuje osobnego wejścia/ekranu Autorzy.

## Zmiany lokalnego kandydata — 19.12.2026

- Dodano do iOS dostępny przycisk otwierający formularz wiadomości tekstowej podczas połączenia Gemini Live. Wysyłka przechodzi przez `GeminiLiveTransport.sendText`; wiadomość trafia do transkryptu dopiero po udanym wysłaniu. Przy redagowaniu zatrzymywana jest aktywna kamera i przywracana po zamknięciu formularza. Zmiany kodu i ich lokalizacje są w repo; nie są jeszcze zweryfikowane buildem Apple ani UI VoiceOver.
- Ekran zapisanego transkryptu ma teraz `ShareLink`; treść udostępnienia obejmuje tytuł, wszystkie wpisy w kolejności oraz etykietę mówcy. Nowe etykiety są w 14 lokalizacjach Apple.
- Weryfikacja dostępna lokalnie: pełne kontrakty Python 86/86 PASS; hostowy Swift harness PASS (2 przypadki formatowania transkryptu i payload tekstowej tury Gemini); `swiftc -frontend -parse` PASS. To nie jest XCTest, type-check Apple SDK, build iOS ani IPA.

## Szczegółowa mapa zastanych opcji i reguł

Poniższy wykaz dotyczy produkcyjnych ekranów i kontrolek, nie tylko nazw klas. Wartości wymagają zachowania przy przenoszeniu do nowego podziału.

#### Android — ustawienia (`showSettings`)

1. Gemini/API: pole klucza, wklejenie, link do pobrania klucza, usunięcie, walidacja formatu i zapis wraz z pozostałymi ustawieniami; zapisany klucz jest odszyfrowywany asynchronicznie do pola edycji. Pole wyłącza autofill i zapis stanu widoku, lecz obecnie nie jest maskowane (brak typu hasła) — docelowo wymagane maskowanie i jawna, dostępna akcja odsłonięcia. Klucz chroni `ApiKeyStore` (Android Keystore + AES/GCM).
2. Instrukcja asystenta: wielowierszowa edycja, osobny draft dla języka, przywrócenie domyślnej instrukcji; drafty niewybranego języka są zachowywane.
3. Głos Gemini: przycisk wyboru katalogu głosów, podgląd głosu i zależność wyboru od dostępnego klucza.
4. Lokalny TTS: przełącznik domyślnie OFF, opis działania, katalog dostępnych systemowych głosów, skrót do ustawień TTS systemu. Katalog jest odczytowy; ustawienia silnika obsługuje system.
5. Zapisywanie transkrypcji: przełącznik domyślnie ON. Wyłączenie blokuje nowe zapisy i ukrywa/odmawia nawigacji Historia/Ulubione; samo OFF nie kasuje istniejących rozmów.
6. Meta DAT (tylko gdy SDK dostępne): rejestracja, aktualny stan rejestracji, test połączenia/strumienia, jawne żądanie zgody kamery, wyrejestrowanie z potwierdzeniem oraz automatyczny wybór źródła obrazu. Test pobiera klatkę i nie wysyła jej do Gemini. Stan rejestracji, wykrycia i połączenia są odrębne.
7. Jakość obrazu: osobne grupy LOW/MEDIUM/HIGH dla kamery telefonu i Meta; zachować dwa niezależne zapisy preferencji.
8. Dźwięk: ochrona przed echem (checkbox, domyślnie OFF).
9. Gest potrząśnięcia: włącz/wyłącz (domyślnie ON), zwijany wybór czułości LOW/STANDARD/HIGH; przy wyłączeniu czułość jest niedostępna.
10. Rozliczenia i skrót: link do Google AI Studio Billing oraz przypięcie skrótu rozmowy.
11. Zdjęcia: nazwy przyjazne (domyślnie ON), data w nazwie (domyślnie ON), aktualna lokalizacja, otwarcie katalogu, wybór katalogu systemowym pickerem i powrót do domyślnego.
12. Kopie: import JSON; eksport JSON; checkbox „dołącz klucz API” (w Androidzie domyślnie zaznaczony — eksport klucza wymaga zachowania tej jawnej opcji i informacji o skutku); obsługa wersji, treści transkryptów i ustawień.
13. Zapis: jawny przycisk Zapisz; niezapisane zmiany są wykrywane i chronione potwierdzeniem przy wyjściu. Po zapisaniu wraca Home; komunikat o wyniku, wersja i istniejący kontakt autorów pozostają dostępne.

#### Android — pozostałe widoki i akcje

- Welcome/onboarding: wprowadzenie, zapis klucza i powrót/uruchomienie rozmowy; shortcut może kontynuować przez Ustawienia.
- Home: start rozmowy tylko przy skonfigurowanym kluczu; Historia i Ulubione tylko przy włączonym zapisie transkrypcji; informacja o aktualizacji; Pomoc; „Co nowego”. Wariant Standard ma bezpośrednie wejście Ustawienia; Meta przenosi je do głównej zakładki. Kontrola aktualizacji jest obecnie wyłączona w `ReleaseUpdater` (`UPDATE_CHECKS_ENABLED = false`), więc nie wolno przedstawiać tej informacji jako działającego mechanizmu pobierania/instalowania aktualizacji.
- Call: stan połączenia, start/koniec, mikrofon, kamera, zmiana źródła, lampa, zdjęcie, udostępnienie ekranu tam, gdzie jest obsługiwane, panel transkrypcji, pole tekstu i dodatkowe akcje; sterowanie głosowe oraz gesty. Wymagane zgody są proszone przy użyciu danej funkcji, nie wszystkie przy starcie.
- Historia/Ulubione: lista i pusty stan; otwarcie rozmowy/transkryptu; wznowienie; udostępnienie; zmiana nazwy; dodanie/usunięcie ulubionego; usunięcie; zaznaczanie wielu i operacje zbiorcze; powrót do listy.
- Pomoc: wskazówki mobilne, potrząśnięcie, historia, sterowanie rozmową, przykładowe komendy głosowe, światło i odsyłacz do „Co nowego”.
- Dodatkowe okna systemowe: katalog TTS, wybór/preview głosu, wybór katalogu zdjęć, import/eksport dokumentu, potwierdzenia usunięcia/wyrejestrowania, zgody kamery/mikrofonu/udostępniania ekranu oraz zgoda instalacji aktualizacji.

#### iOS — zastane widoki, opcje i reguły

- Home: start; Historia i Ulubione pod warunkiem `conversationTranscriptionEnabled`; Ustawienia. Brak wejścia Pomoc, Autorzy i pełnej Diagnostyki.
- Call: stan i start/koniec; mikrofon, kamera, przednia/tylna kamera, zdjęcie, światło, transkrypcja oraz udostępnienie ekranu tylko na macOS. Ustawienia potrząśnięcia działają na iOS, globalne skróty klawiaturowe są wariantem macOS.
- Historia: pusty stan; transkrypt, kontynuacja, wybór wielu, zmiana nazwy, ulubione, usuwanie pojedyncze i grupowe; akcje dostępności są udostępnione jako natywne akcje VoiceOver.
- Ustawienia API: tekstowe pole klucza, wklej, link pobrania, usuwanie z potwierdzeniem; klucz zapisuje się w Keychain. Obecne pole API nie jest maskowane (także Android); należy maskować po obu stronach i dodać jawne, dostępne odsłonięcie. Ustawienia zapisują się automatycznie po zmianie i przy zamknięciu ekranu; zmiana klucza zapisuje się przy submit/utracie fokusu.
- Rozmowa: wybór języka, edycja instrukcji/reset, wybór głosu Gemini z katalogiem/podglądem, transkrypcja ON domyślnie, ochrona echa, lokalny TTS i wybór realnie dostępnego głosu systemowego; katalog TTS jest rozwijany i informacyjny.
- Kamera i Meta (iOS): odrębna jakość kamery telefonu i Meta, auto wybór źródła, status rejestracji, wykrycia i połączenia, rejestracja/wyrejestrowanie, test strumienia jednej klatki z wynikiem i jawne żądanie zgody. To nie jest pełna diagnostyka mikrofonu, kamery telefonu ani Gemini.
- Gesty: włączanie potrząśnięcia i czułość. Dane: import/eksport archiwum JSON; checkbox eksportu klucza domyślnie OFF wraz z ostrzeżeniem/bezpiecznym wariantem. Link do rozliczeń. Informacje zawierają trzech autorów i ich linki e-mail oraz wersję.
- Katalogi wyboru języka/głosu, arkusze importu/eksportu, potwierdzenie usunięcia klucza i wyrejestrowania Meta, alert błędu i uprawnienia aparatu/mikrofonu są osobnymi stanami do zachowania.
- `RootView` jest współdzielony z macOS. Zmiany nawigacji Vena AI muszą być ograniczone do iOS Meta, nie wpływać na Standard ani macOS.

### Luki wymagające zbudowania lub osobnego pomiaru

- Apple `CFBundleDisplayName` jest ustawiony na „Vena AI”, ale `app.name` w 14 wspólnych lokalizacjach nadal brzmi „Proactiview” i `RootView` odczytuje ten klucz na ekranie Home. Meta iOS musi pokazywać „Vena AI” bez zmiany wspólnych zasobów Standard/macOS; pełną nazwą pozostaje dokładnie „Virtual Eyes, Narrating Assistant”.
- Wspólny, dostępny podział Meta na dwie główne zakładki: Vena AI/rozmowa oraz Ustawienia.
- iOS: Pomoc dostępna bezpośrednio z widoku rozmowy; zachować i przenieść treść wskazówek już istniejącą na Androidzie.
- Android i iOS: oddzielne wejście Autorzy i pełna lista trzech osób, bez usuwania istniejących kontaktów.
- Ekran diagnostyczny dla kamery telefonu, mikrofonu, Meta DAT i Gemini/połączenia, ze statusem każdego testu, wymaganymi uprawnieniami osobno oraz raportem do skopiowania bez sekretów. Obecny test Meta nie zastępuje testów mikrofonu, kamery telefonu ani Gemini.
- iOS: pole klucza musi być maskowane; zachować zapis do Keychain i istniejące działania wklejenia/usunięcia.
- Test urządzeniowy nie został wykonany dla pełnej ścieżki rozmowy, mikrofonu, kamery, Gemini i okularów. Build/debug APK nie stanowi takiego dowodu.

## Docelowa mapa nawigacji Meta

1. Zakładka `Vena AI` prowadzi do głównego widoku rozmowy i zachowuje wszystkie wejścia: Start, Historia, Ulubione, Pomoc, Autorzy, Diagnostyka oraz komunikat o aktualizacji. Historia/Ulubione pozostają ukryte i niedostępne, gdy zapis transkrypcji jest wyłączony.
2. Zakładka `Ustawienia` prowadzi do dotychczasowych opcji w tej samej kolejności logicznej; klucz Gemini pozostaje na początku. Meta, jakość obu kamer, dźwięk/TTS, historia/transkrypcja, gesty, kopie, zdjęcia, billing i wersja nie mogą zniknąć ani zmienić działania.
3. Pomoc, Autorzy, Historia i Diagnostyka otwierają osobne ekrany z dostępnym nagłówkiem i przyciskiem Wstecz. Nie wolno wejść do Diagnostyki kosztem utraty niezapisanych ustawień.
4. Zmiany marki/nawigacji dotyczą tylko Meta. Standard i macOS zachowują dotychczasowe etykiety, ścieżki oraz układ.

### Mapa przeniesienia elementów do docelowych dwóch kart

- Karta `Vena AI`: nagłówek marki i stanu, Rozpocznij rozmowę, Historia, Ulubione, Pomoc, Autorzy, Diagnostyka, informacja o aktualizacji i „Co nowego”. Historia/Ulubione są ukryte i niedostępne przy OFF. „Co nowego” pozostaje dostępną treścią; informacja o aktualizacji nie może sugerować działającego sprawdzania/pobierania, bo ta funkcja jest obecnie wyłączona.
- Rozmowa pozostaje pełnoekranowym ekranem potomnym i zachowuje wszystkie kontrolki: Start/Koniec, mikrofon, kamera i źródło, lampa, zdjęcie, tekst, dodatkowe akcje, transkrypt, gesty oraz platformowe skróty. Nie przenosić ich do nowej karty ani nie usuwać.
- Karta `Ustawienia`: Gemini/klucz, instrukcja i język, głos Gemini, lokalny TTS, zapis transkrypcji, Meta DAT, jakość kamery telefonu, jakość kamery okularów, ochrona echa, potrząśnięcie/czułość, rozliczenia, przypięcie skrótu, opcje plików zdjęć, kopie, wersja i zachowana informacja kontaktowa. Wszystkie wartości, zapisy, walidacje, potwierdzenia, import/eksport i działania zewnętrzne pozostają bez zmian, chyba że osobne wymaganie jawnie zmienia bezpieczeństwo pola klucza.
- `Welcome` pozostaje ścieżką pierwszego uruchomienia/braku klucza; Historia, Ulubione, Pomoc, Autorzy, Diagnostyka, transkrypt i „Co nowego” są osobnymi ekranami z dostępnym nagłówkiem oraz natywnym powrotem. Wejście do Diagnostyki nie może porzucić niezapisanych ustawień.
- Funkcje specyficzne dla platformy pozostają specyficzne: przełączniki potrząśnięcia na iOS/Android, globalne skróty i udostępnianie ekranu na macOS, Meta DAT wyłącznie w obsługiwanym wariancie iOS/Android. Nie tworzyć pozornego parytetu tam, gdzie brakuje API lub SDK.

## Wymagania z wcześniejszych ustaleń, których nie wolno utożsamić z gotowym kodem

- Dwie główne karty w jednym natywnym oknie: `Vena AI` i `Ustawienia`; Pomoc pozostaje dostępna bezpośrednio z widoku rozmowy. Pełna nazwa rozwinięcia marki to dokładnie `Virtual Eyes, Narrating Assistant`; krótka nazwa UI to `Vena AI`.
- W karcie ustawień przewidzieć logiczne sekcje Modele, Mowa, Integracje, Transkrypcje i prywatność, Diagnostyka i testy, Autorzy oraz O aplikacji. Inwentarz bieżącego repozytorium nie wykazał lokalnych ekranów/modeli Gemma ani Whisper; nie przenosić ich z innego projektu. W sekcji Modele tego produktu uwzględnić istniejący klient Gemini i bezpieczne zarządzanie jego kluczem/głosem, nie deklarując nieistniejącego katalogu lokalnych modeli.
- Wpisany klucz Google Gemini musi być maskowany, dawać jawną, dostępną akcję odsłonięcia oraz zachować obecne bezpieczne magazyny Android Keystore/AES-GCM i iOS Keychain. Klucz nie może trafić do transkryptu, raportu diagnostycznego ani logu. Status „zapisano klucz” nie oznacza „Gemini połączone”; wyłącznie rzeczywista odpowiedź klienta może potwierdzić połączenie.
- Historia jest domyślnie włączona. Wyłączenie zatrzymuje nowe zapisy i ukrywa/odmawia Historia oraz Ulubione, ale nie usuwa archiwum; ponowne włączenie przywraca dostęp do zachowanych rozmów. Wymagany test przejścia OFF→ON i trwałości.
- Diagnostyka ma osobno wykazywać testy kamery telefonu, mikrofonu, Meta DAT i Gemini/połączenia oraz każdy wymagany permission/consent. Statusy obejmują co najmniej: nie uruchomiono, w toku, sukces, błąd, wymagane uprawnienie, niedostępne i nie dotyczy. Nie pytać o zbędne zgody. Raport kopiowany przez użytkownika nie może zawierać klucza ani treści prywatnej.
- Wymaganie głosowych skrótów z wcześniejszego planu obejmuje uruchomienie aplikacji, rozpoczęcie/zakończenie rozmowy i komendy definiowane przez użytkownika. Zweryfikować możliwości oficjalnego API Meta DAT, Androida i iOS; do czasu pomiaru oznaczyć jako otwarte, bez obietnicy, że system pozwala uruchomić aplikację lub rozmowę z zewnątrz.
- Autorzy: osobny, dostępny ekran z trzema osobami i zachowaniem zatwierdzonych atrybucji/kontaktów. Każdy link e-mail ma czytelną nazwę. Nie dopisywać danych niepotwierdzonych w aktualnych zasobach/historii.
- W stanie bazowym 17.12 użytkownik wcześniej wskazał `info.screenreaders.vena`; identyfikator nie został wtedy zmieniony, a otwarta pozycja została domknięta lokalną zmianą kandydata z 18.12 opisanej na początku dokumentu. Wpływ migracji instalacji/podpisu iOS wymaga osobnego odbioru.

## Kryteria odbioru

- TalkBack i VoiceOver odczytują nazwę, rolę, stan wybranej zakładki oraz etykietę wszystkich wejść; nawigacja działa klawiaturą i gestami czytnika.
- Start rozmowy, ustawienia, historia, ulubione, Pomoc, autorzy, diagnostyka, menu rozmowy, aktualizacja, kopie i akcje transkryptu pozostają dostępne. Nie wystarczy, że ekran się kompiluje.
- Transkrypcja jest ON domyślnie. OFF zatrzymuje nowe zapisy, ukrywa Historię/Ulubione, nie usuwa archiwum; po ponownym ON zachowane wcześniejsze rozmowy wracają. Wymagany test OFF→ON i test trwałości.
- Klucz jest maskowany w UI, chroniony przez Keystore/Keychain, nie trafia do raportu diagnostycznego ani logów. Test Gemini nie może ogłaszać sukcesu bez rzeczywistej odpowiedzi usługi.
- Diagnostyka pokazuje per-test: nie uruchomiono, trwa, sukces, błąd, wymagane uprawnienie, niedostępne albo nie dotyczy. Dla każdej ścieżki wykazuje stan wymaganych zgód systemowych; nie prosi o zbędne uprawnienia. Kopiowany raport jest pozbawiony kluczy, tokenów i treści prywatnej.
- Lista autorów jest kompletna i zgodna z potwierdzonymi danymi; linki e-mail są aktywne i mają czytelną nazwę.
- Android: lint, testy jednostkowe Standard/Meta i build obu flavorów; test kontraktowy przechodzi i potwierdza izolację Standard. Testy automatyczne nie zastępują testu fizycznego.
- iOS: testy XCTest/UI i build na macOS runnerze; obecny WSL nie ma `xcodebuild`. Nie uruchamiać Actions ani nie publikować bez osobnej zgody.
- Po zmianie sprawdzić nazwę aplikacji w zasobach wynikowego APK/archiwum, zachowanie identyfikatorów i wersji oraz wszystkie lokalizacje. Oddzielić wynik kompilacji od testu urządzeniowego.

## Pliki i testy

- Android: `app/src/main/java/pl/proactivelive/app/MainActivity.java`, `ApiKeyStore.java`, `HistoryRecordingPolicy.java`, `CallService.java`, zasoby `app/src/main/res` i overlay `app/src/meta/res`.
- iOS: `Apple/Sources/App/RootView.swift`, `AppModel.swift`, `APIKeyStore.swift`, `GeminiLiveTransport.swift`, `Apple/project.yml`, zasoby `Apple/Resources/*/Localizable.strings`.
- Testy istniejące: `Apple/UITests/AccessibilityAuditTests.swift`, `tools/test_ios_build_contract.py`, testy Android flavorów i DAT. Dodać kontrakt na Vena AI, dwie zakładki, Pomoc, Autorów, zachowanie klucza i transkrypcji.
- Nie commitować, pushować ani uruchamiać workflow w ramach lokalnej implementacji bez nowej zgody. Zachować istniejące instalacje i identyfikatory pakietów.
