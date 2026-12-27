# Moje ramki

Prosta aplikacja na iPhone'a, która wysyła zdjęcia prosto na ramki Frameo w tej
samej sieci Wi-Fi. Bez dodatkowego serwera, bez komputera po drodze, bez konta
i bez zmian w oprogramowaniu ramek.

## Instalacja na iPhonie

Potrzebne są: Mac z Xcode 26 lub nowszym (sprawdzone z 27.2), iPhone z iOS 17
lub nowszym, kabel i zwykłe konto Apple.

1. Otwórz `MojeRamki.xcodeproj` w Xcode.
2. **Xcode → Settings → Accounts**: dodaj swoje konto Apple.
3. Kliknij projekt **MojeRamki** na liście plików, wybierz cel **MojeRamki** i
   zakładkę **Signing & Capabilities**. W polu **Team** wybierz swoje konto.
   Jeśli Xcode zgłosi, że identyfikator jest zajęty, zmień **Bundle Identifier**
   na własny, np. `com.twojenazwisko.mojeramki`.
4. Podłącz iPhone'a kablem, odblokuj go i zaufaj komputerowi.
5. Na iPhonie włącz **Ustawienia → Prywatność i ochrona → Tryb dewelopera** i
   uruchom telefon ponownie.
6. W Xcode wybierz swojego iPhone'a na górnym pasku i naciśnij **⌘R**.
7. Gdy telefon nie pozwoli otworzyć aplikacji, wejdź w **Ustawienia → Ogólne →
   VPN i urządzenia**, wybierz swoje konto i zaufaj mu.

Z bezpłatnym kontem Apple aplikacja działa 7 dni. Potem trzeba powtórzyć krok 6;
lista ramek zostaje. Płatne konto Apple Developer wydłuża ten czas do roku.

## TestFlight, tylko do własnych testów

Wymaga płatnego członkostwa w Apple Developer Program. Bezpłatne konto Apple
nie ma dostępu do TestFlight.

1. W [App Store Connect](https://appstoreconnect.apple.com) utwórz aplikację
   (**Apps → + → New App**): iOS, język polski, własny identyfikator (ten sam, który ustawiłeś w Xcode). Jeśli nie ma go
   na liście, najpierw zarejestruj go w
   [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list).
2. Wyślij wersję na jeden z dwóch sposobów:
   - w Xcode: **Product → Archive**, potem **Distribute App → TestFlight
     Internal Only**;
   - skryptem `Distribution/upload-to-testflight.sh`, z kluczem App Store Connect API o najwęższej roli, która pozwala na
     podpisywanie w chmurze Apple i wysyłkę. Klucz trzymaj poza repozytorium. Potrzebne zmienne są opisane na jego początku.
3. Aplikacja zawiera własne szyfrowanie (Curve25519, XSalsa20, Poly1305).
   Repozytorium nie zawiera deklaracji zwolnienia z wymogów eksportowych
   (`ITSAppUsesNonExemptEncryption` nie jest ustawione). Przed udostępnieniem
   trzeba samodzielnie ocenić wymogi eksportowe i podać wymagane informacje w
   App Store Connect.
4. Utwórz grupę testów wewnętrznych i dodaj do niej tylko siebie. Potem
   zainstaluj aplikację przez TestFlight na iPhonie.

Oba sposoby oznaczają wersję jako wewnętrzną, więc nie da się jej udostępnić
testerom z zewnątrz ani w App Store. Wersja w TestFlight działa 90 dni.

## Pierwsze użycie

1. Na ramce dotknij **Dodaj znajomego**. Pojawi się 10-cyfrowy kod, ważny
   12 godzin.
   Obok jest ten sam kod jako QR.
2. W aplikacji dotknij **Dodaj ramkę**, a potem **Skanuj kod QR** i skieruj
   aparat na ramkę. Połączenie zacznie się samo, a ramka bez wpisanej nazwy
   nazwie się „Ramka 1”. Zamiast skanować można wpisać kod i nazwę i dotknąć
   **Połącz**.
3. Wybierz zdjęcia, zaznacz ramki i dotknij **Wyślij**. Za pierwszym razem
   iPhone zapyta o dostęp do sieci lokalnej. Trzeba się zgodzić, bo bez tego
   aplikacja nie zobaczy ramek.

Można wybrać kilkaset zdjęć naraz. Pasek pokazuje, ile z nich jest już
wczytanych, a te z iCloud pobierają się dłużej. **Wyślij** można dotknąć od
razu: wysyłanie zacznie się samo, gdy zdjęcia się wczytają. Aplikacja musi
zostać otwarta. Zdjęcie, które się nie wczyta, nie zatrzymuje pozostałych i
można je potem wczytać ponownie.

Przytrzymaj ramkę na liście, żeby zmienić jej nazwę albo ją usunąć.

## Co i kiedy łączy się z internetem

| Krok | Połączenie |
| --- | --- |
| Dodanie ramki, raz dla każdej | Serwery Frameo. Tylko one wiedzą, która ramka pokazuje dany kod. Dostają kod bez trzech ostatnich cyfr. Serwery poznają też klucz publiczny aplikacji (stały identyfikator tej instalacji) i, jak przy każdym połączeniu, adres IP telefonu. Żadne zdjęcie tędy nie przechodzi. |
| Wysyłanie zdjęć | Prosto z telefonu na sparowaną ramkę znalezioną przez Bonjour, w szyfrowanym połączeniu (bez sieci komórkowej). Zdjęcia nie trafiają na serwery Frameo, a aplikacja nie ma drogi zapasowej przez chmurę. Telefon i ramka muszą być w tej samej sieci lokalnej. |

Klucz telefonu i lista ramek są w pęku kluczy iPhone'a, tylko na tym
urządzeniu. Na nowym telefonie ramki trzeba dodać ponownie.

Przed wysłaniem zdjęcia (także HEIC) są zamieniane na JPEG o dłuższym boku do
2560 pikseli. Lokalizacja i pozostałe metadane są usuwane, a data wykonania (albo bieżąca, gdy jej brak) oraz nazwa urządzenia
podawana przez iOS (zwykle ogólna, np. „iPhone”) jako nadawca trafiają na
ramkę osobno. Filmów i Live Photos aplikacja nie wysyła: z Live Photo
trafia samo zdjęcie.

## Ograniczenia

- Protokół Frameo nie jest publiczny. Aplikacja korzysta z tego, co ustaliły
  projekty unframeo i opensdg, więc aktualizacja ramek może ją zepsuć.
- Telefon i ramka muszą być w tej samej sieci. Sieć dla gości albo izolacja
  urządzeń w routerze zwykle blokuje połączenie.
- Jeśli połączenie zerwie się tuż przed potwierdzeniem zdjęcia, ponowne wysłanie
  może zapisać to jedno zdjęcie na ramce dwa razy.

## Testy

Testy jednostkowe uruchamia **⌘U** w Xcode. Testy ekranów są wtedy pomijane, bo
potrzebują zastępczych ramek:

```bash
TestSupport/run-ui-tests.sh "iPhone 17"
```

Test z setkami zdjęć działa tylko z ustawioną zmienną
`TEST_RUNNER_MOJERAMKI_BULK=284`, gdy symulator ma w bibliotece więcej zdjęć.

Skrypt wymaga Go. Uruchamia na Macu zastępczy serwer Frameo i cztery ramki
zbudowane z kodu testowego unframeo, a potem przechodzi przez aplikację w
symulatorze: parowanie, wybór zdjęć, wysyłanie, błędy. Nie łączy się z żadną
prawdziwą ramką.

**Prywatność:** używaj osobnego symulatora bez prywatnych zdjęć i bez
prawdziwych ramek, bo testy usuwają i podmieniają zapisane ramki aplikacji.
Testy wybierają zdjęcia z biblioteki symulatora i zapisują je wraz z logami
oraz zrzutami ekranu w katalogach `TestSupport/fakeframe/.work/` i `*.xcresult`.
Nie publikuj tych plików. Testy uruchamiaj w zaufanej sieci lokalnej.

Po dodaniu lub usunięciu plików odśwież projekt poleceniem `xcodegen`.

## Licencja

GNU GPL w wersji 3 (GPL-3.0-only), bo obsługa protokołu wywodzi się z
[unframeo](https://github.com/borje/unframeo) i
[opensdg](https://github.com/Sonic-Amiga/opensdg). Pełny tekst jest w `LICENSE`,
a informacje o użytych projektach i czcionkach w `THIRD_PARTY_NOTICES.md`. Na
iPhonie: **Ustawienia → Aplikacje → Moje ramki → Licencje**.

README projektu opensdg zawiera zakaz komercyjnego użycia jego kodu.
Przytaczamy go dla przejrzystości; ten projekt nie dodaje własnego zakazu
komercyjnego. Usługi Frameo mogą mieć osobne warunki.

Aplikacja jest niezależna i nie jest powiązana z Frameo ani Trifork ani przez
nie wspierana. Znaki towarowe należą do ich właścicieli.
