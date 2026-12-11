# Leonida Patrol – Roadmap (Ziel: Polizei-Erlebnis im Stil von LSPDFR)

Stand: 2026-12-11, VISE 0.4.0, Spiel 1.0.2.1.

Legende: **Risiko** = wie sicher die nötigen Spielfunktionen (Natives) sind.
niedrig = verifiziert/schon im Mod erprobt · mittel = Research-Signatur, Experiment · hoch = unbekannt, braucht Forschung.

---

## Phase 0 – Stabil machen (jetzt)
Alles Gebaute im Spiel testen, bevor Neues draufkommt.

- [ ] Rechts ranfahren (Pull-aside-Task), Fahrer bleibt im Auto
- [ ] Flucht-Task bei Dispatch-Verdächtigen, kein „Herumschleudern“
- [ ] Keine Cops als Verdächtige
- [ ] „Order out“: Fahrer bleibt draußen, fährt nach Strafzettel/Gehen-lassen weiter
- [ ] Blaulicht bleibt beim Aussteigen an
- [ ] Dispatch-Stimme im Spiel (Ortsnamen stimmen?)
- [ ] Uniform an/aus über mehrere Dienste und Script-Updates
- [ ] Verfolgung endet sinnvoll (Motorschaden-Grenze ggf. lockern)

## Phase 1 – Verkehrskontrolle wie bei LSPDFR
Das Herzstück: eine Kontrolle soll sich nach echter Polizeiarbeit anfühlen.

| Feature | Was es macht | Risiko |
|---|---|---|
| Kennzeichen abfragen | Vor dem Anhalten: Halter, gestohlen?, Versicherung, offene Haftbefehle | niedrig (eigene Daten) |
| Ausweis & Akte | Name, Alter, Adresse, Vorstrafen, Führerscheinstatus – konsistent pro Person | niedrig |
| Fragen stellen | „Wohin unterwegs?“, „Getrunken?“ – Antworten passend zur Akte, Lügen möglich | niedrig |
| Alkohol-/Drogentest | Atemtest mit Promillewert, Konsequenzen | niedrig |
| Durchsuchen | Person und Auto getrennt, Fundstücke mit Folgen | niedrig |
| Bußgeldkatalog | Strafzettel mit Delikt und Betrag statt pauschal | niedrig |
| Verdächtiger reagiert | Kooperativ, nervös, haut zu Fuß ab, wird aggressiv | **hoch** (Kampf-/Flucht-Tasks unverifiziert) |
| Menü im Rockstar-Stil | Kontrolle über das neue UI-Kit (F10 Mods-Hub) statt Notbehelf-Menü | mittel (neu in 0.4.0) |

## Phase 2 – Echte Einsätze mit Szenen (VISE 0.4.0: Personen/Fahrzeuge erzeugen)
Bisher sind Verdächtige nur zufällige Fahrer aus dem Verkehr. Mit `_CREATE_PED` / `_CREATE_VEHICLE` können wir Einsatzorte selbst aufbauen.

| Einsatz | Inhalt | Risiko |
|---|---|---|
| Verkehrsunfall | Zwei beschädigte Autos, Beteiligte, Zeugen befragen, Abschleppen | mittel |
| Ladendiebstahl / Raub | Verdächtiger an einem Laden (POI-Liste von vise-menu), Festnahme | mittel |
| Häuslicher Streit | Zwei Personen, schlichten oder festnehmen | mittel |
| Verdächtige Person | Ansprechen, durchsuchen, Haftbefehl? | mittel |
| Schüsse gefallen | Bewaffneter Verdächtiger | **hoch** (Waffen geben geht aus Luau nicht) |
| Einsatzort auf der Karte | Eigener Map-Punkt + Missionstext („Fahre zu …“) | niedrig (0.4.0) |

## Phase 3 – Verstärkung & Dienste
| Feature | Was es macht | Risiko |
|---|---|---|
| Verstärkung rufen | Streifenwagen mit Officern fährt mit Blaulicht zu dir | mittel (Fahr-Task) |
| Gefangenentransport sichtbar | Transporter kommt wirklich und holt den Gefangenen ab | mittel |
| Abschleppdienst | Auto des Verdächtigen wird abgeholt | mittel |
| Rettungsdienst | Bei Verletzten/Toten | mittel |
| Funkcodes | „Code 4“, „10-4“ – Status per Tastenkombination melden | niedrig |

## Phase 4 – Verfolgungen
| Feature | Was es macht | Risiko |
|---|---|---|
| KI-Cops steigen ein | Andere Streifen beteiligen sich an der Verfolgung | mittel |
| Verfolgung zu Fuß | Verdächtiger springt raus und rennt | **hoch** |
| Funkverkehr während Verfolgung | Richtung, Straße, Geschwindigkeit ansagen | niedrig (Stimme vorhanden) |
| Verfolgung abbrechen / verloren | Fahndung bleibt offen, später wieder gesichtet | niedrig |

## Phase 5 – Atmosphäre & Werkzeuge
| Feature | Was es macht | Risiko |
|---|---|---|
| Polizeicomputer (MDT) als Handy-App | Personen/Kennzeichen abfragen, Einsatzliste, Schichtbericht | mittel (Handy-Apps neu in 0.4.0) |
| Mehr Funk | Kennzeichen buchstabieren, Einheitennummer, Hintergrundfunk anderer Einheiten | niedrig |
| Polizeifunk-Sender | Scanner-Geräusche als eigener Radiosender im Radio-Rad | mittel (0.4.0) |
| Spind auf der Wache | Uniform wählen (Polizei/Sheriff/Highway Patrol), Ausrüstung auffüllen | mittel |
| Dienstwagen wählen | An der Wache Streifenwagen-Modell aussuchen und erzeugen | mittel |
| Schichtbericht | Am Dienstende: Festnahmen, Strafzettel, XP | niedrig |

## Phase 6 – Karriere
- Ränge schalten Einsätze, Fahrzeuge und Ausrüstung frei
- Behörden: Stadtpolizei, County Sheriff, Highway Patrol mit eigenen Gebieten
- Mehr eingebaute Wachen (der Spieler markiert sie, wir übernehmen sie fest)
- Ruf-System: falsche Festnahmen / Gewalt kosten Ansehen, Beschwerden

---

## Grenzen, die wir kennen
- Waffen kann ein Luau-Script nicht vergeben (nur vise-menu von Hand).
- KI-Befehle (Hände hoch, Kampf, Flucht zu Fuß, Festnahme-Animation) sind nicht verifiziert: jedes davon ist ein Experiment mit Absturzrisiko.
- Keine Spielfunktion für Stadtteil-/Straßennamen: Orte kommen aus unserer eigenen Liste.
- Ein Sound gleichzeitig (Funkclips werden nacheinander abgespielt).

## Vorschlag für die Reihenfolge
1. Phase 0 abschließen (Tests).
2. Phase 1 ohne die riskanten Reaktionen: Kennzeichen, Akte, Fragen, Atemtest, Bußgelder, Menü im UI-Kit.
3. Phase 2 mit Verkehrsunfall als erstem gebautem Einsatz (testet Erzeugen von Autos und Personen).
4. Phase 3 Verstärkung – sobald Erzeugen und Fahr-Tasks sicher laufen.
5. Danach je nach Lust: Verfolgungen, MDT-App, Karriere.
