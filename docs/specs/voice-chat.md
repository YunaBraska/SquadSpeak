# SquadSpeak specification

Requirements (SS) define behavior. The [decision register](#decision-register) records resolved and open questions. Acceptance scenarios (A) describe how to verify behavior. For delivery status see the [roadmap](../roadmap.md) and the [published packages](https://github.com/YunaBraska/SquadSpeak/releases).

SquadSpeak is a compact C++/Qt voice and channel-chat application. Desktop comes first; mobile retains the agreed free feature set within demonstrated OS capabilities. A device's hosting service is independent of its personal participation. The host decrypts room chat and voice. Private conversations have the separate protection in SS-176. Free use remains possible without an Internet service or purchase.

## Confirmed decisions and provenance

U0-U179 refer to the [decision history preserved with the 2026.12.28 release](https://github.com/YunaBraska/SquadSpeak/blob/3f539ba703cc1447db18dff6b69706f89f879e52/docs/specs/voice-chat.md#L7-L205).
Offline, use `git show 2026.12.28:docs/specs/voice-chat.md`. These IDs explain why a rule exists.
Keep the details a requirement explicitly references. Earlier alternatives and
one-time delivery requests do not create additional requirements.

- U13-U15 settled on a shared C++ core with thin platform bindings. U10's Java proposal is retired.
- SS-003/004 define one native channel per room, including the default room. SS-044 through SS-046 replace contact matching with admission decisions. Changing a password affects the next join and preserves connected peers and device approvals (U48).
- SS-024 assigns expiry per message. U6's 24 hours is the default. SS-174 covers private conversations.
- SS-170/171 replace the earlier merchant and device-activation proposals. SS-159 governs Store builds.
- SS-014/092 depend on O-03, SS-182 on O-29. SS-187 constrains a future reporting action under O-31. None of these references approves a new service or claims delivery.

## Bestätigte Anforderungen


MUST beschreibt verbindliches Verhalten. Eine Anforderung mit offener
Abgrenzung ist noch nicht implementierungsbereit. Der aktuelle Umsetzungsstand
steht ausschließlich in der [Roadmap](../roadmap.md).

| ID | Verhalten | Herkunft / offene Abgrenzung |
| --- | --- | --- |
| SS-001 | Die Desktop-App MUST ihre Bedienung über die Menüleiste beziehungsweise den System-Tray des unterstützten Betriebssystems anbieten. | U0/U10/U11; macOS-Menüleiste bleibt das ursprüngliche Bedienziel. Verhalten ohne verfügbaren Tray: O-06/O-07; mobile Bedienung: O-11. Menüleisten-/Tray-Schnellaktionen: Mikrofon, Sprachausgabe, Verlassen und Radio. Mikrofon, Sprachausgabe und Verlassen sind nur bei bestehender Sprachverbindung sichtbar und verwenden im Fernsteuermodus den Zielzustand und dessen Rechte. „Radio“ ist ein Untermenü und nur während des Sprachbeitritts in einen eigenen lokalen Channel sichtbar. Senderauswahl, Markierung des laufenden Senders und Stopp beziehen sich ausschließlich auf diesen Channel, auch bei mehreren eigenen Channels. Das Untermenü zeigt gespeicherte Sender und gegebenenfalls den zuletzt aus dem Katalog gewählten Sender. „Browse stations“ öffnet die bestehende Stationsansicht für denselben Channel, auch wenn gerade ein anderer Textchat sichtbar ist. Ohne Sender bleibt die Stationssuche erreichbar. Das Verbergen der Schnellaktion beendet keine laufende Übertragung des eigenen Hosts. Die Sendermarkierung erscheint erst bei laufender Wiedergabe. Ein fehlgeschlagener Start aus dem Tray öffnet die Stationsansicht mit dem bestehenden Fehlerhinweis. Automatische Wiederverbindungen öffnen die Ansicht nicht erneut. Bestehende App-Töne bleiben unabhängig. „Recent“ ersetzt den separaten „Channels“-Menüeintrag und bleibt ein Untermenü. Die vollständige Channel-Liste öffnet sich weiterhin über den normalen Klick auf das App-Symbol. „Recent“ zeigt höchstens acht zuletzt verwendete Hosts, neueste zuerst, je Host den zuletzt verwendeten Channel. Grundlage sind die bestehenden gespeicherten Channels und deren `lastJoined`, ohne zweite Historie. Aktiver Eintrag markiert und gegen erneuten Beitritt gesperrt. Auswahl nutzt denselben Beitritts- und Bestätigungsablauf wie die Channel-Liste, auch bei Fernsteuerung. Destruktive Aktionen wie Verlassen, Entfernen und Beenden sind rot markiert, mit lesbarer Auswahl in hellem und dunklem Menü. |
| SS-002 | Die App MUST lokal erreichbare Channels ohne Internetverbindung automatisch finden können. | U0/U1; tatsächlich unterstützte Verbindungswege: O-06. |
| SS-003 | Jedes unterstützte Gerät MUST während des App-Betriebs einen eigenen Standardchannel automatisch bereitstellen. | U1/U12/U64/U95; unabhängig von eigener Teilnahme und Fernmodus. Weitere eigene Channels nach SS-004. Betriebssystemgrenzen und Plattformnachweis: O-06/O-11. |
| SS-004 | Ein Gerät MUST einschließlich Hauptchannel bis zu drei eigene Channels im Standard- und Store-Betrieb und bis zu 32 mit Supporter zulassen. | Jeder Büroraum ist genau ein logischer Channel. U102 bestätigt getrennte Zugänge, Historien und Radios bei gleicher Benutzeridentität und höchstens einer eigenen Sprach-Teilnahme. Bei Ablauf bleiben alle Channels erreichbar. Oberhalb von drei ist im Büro nur Abbau möglich. Die Mediengrenzen aus U104/U106 bleiben bei einem Bildschirmstream und zwei Radiostreams pro Prozess. U173 ersetzt die feste Teilnehmergrenze durch Überlastungsschutz. Neue Sprachbeitritte und Zuschauer dürfen bestehende Gespräche nicht verdrängen. Speicher- und Protokollbudgets bleiben begrenzt. U109/U110 legen Erreichbarkeit und bestätigte Datenlöschung fest. |
| SS-005 | Ein bereits vom Host bestätigter Client MUST den gefundenen Channel ohne Beitrittsanfrage oder erneute manuelle Freigabe betreten können, sofern weitere geltende Zugangsbedingungen erfüllt sind. | U16/U20/U22; Bestätigung nach Anfrage oder im Vorfeld, gespeicherte Entscheidung und optionales Passwort: O-01. |
| SS-006 | Die App MUST das verwendete Mikrofon in den Einstellungen auswählbar machen. | U2; Geräteverlust: O-05. |
| SS-007 | Ohne abweichende Auswahl MUST die App das aktuelle System-Mikrofon verwenden. | U2/U23; Geräteprofil beim Wechsel: SS-068; Fehlerverhalten: O-05. |
| SS-008 | Die App MUST ihr Ausgabegerät einschließlich der Voreinstellung Systemstandard auswählbar machen, um die Echobehandlung zu unterstützen. | U2; tatsächlich verfügbare Wiedergabereferenz: O-03/O-05. |
| SS-009 | Ein Teilnehmer MUST die Wiedergabelautstärke einzelner anderer Teilnehmer lokal von 0 bis 500 % einstellen können. Der Standardwert ist 100 %. Der Spitzenbegrenzer bleibt aktiv. | U0/U23; Ausgabeeinstellungen gehören zum jeweiligen Ausgabegerät: SS-067. |
| SS-010 | Die App MUST einstellbare Frequenzfilter für Sprache anbieten. | U0/U1; genauer Umfang und Signalposition: O-07. |
| SS-011 | Die Audioautomatik MUST die Verständlichkeit der übertragenen Sprache gegenüber unerwünschten Geräuschen verbessern. | U0/U1; Szenarien und messbare Akzeptanz: O-03/O-06. |
| SS-012 | Bei konkurrierenden Audiozielen MUST vollständige, natürliche Sprache Vorrang vor stärkerer Geräuschunterdrückung haben. | U2; Hörtest und Messung: O-03/O-06. |
| SS-013 | Die App MUST lokale Rauschunterdrückung standardmäßig aktiv und in ihrer Stärke bis hin zu Aus einstellbar anbieten. Explizit gespeicherte Mikrofoneinstellungen bleiben erhalten. | U2/U19/U152. |
| SS-014 | Die App MUST eine freiwillige Stimmprobe zur Unterstützung der Sprachverarbeitung anbieten. | U2. Geplant nach U124 und O-03. Nur lokal pro Mikrofon, Profil löschbar, Rohaufnahme danach löschen (U45). |
| SS-017 | Ein Host MUST seinen Channel optional zusätzlich mit einem Passwort schützen können. | U3/U5/U7; durch U16 nicht aufgehoben. Zusammenspiel mit Client-Freigaben: O-01. |
| SS-018 | Ein Client MUST das Channel-Passwort für spätere Beitritte speichern können. | U3; Host-Zuordnung und Verwaltung: O-02. |
| SS-019 | Ein Client MUST einen bekannten Channel mit gespeicherten Zugangsdaten automatisch erneut betreten können. | U3/U4; Auslöser und Auswahl bei mehreren Channels: O-02. |
| SS-020 | Nach einer Verbindungsunterbrechung MUST die App eine automatische Wiederverbindung zum bisherigen Host versuchen können. | U3; Abbruchbedingungen und Zustand: O-02. |
| SS-021 | Bei Host-Ausfall MUST der Channel ohne automatische Übernahme durch einen anderen Rechner bleiben. | U3. |
| SS-022 | Teilnehmer MUST Textnachrichten im Channel austauschen können. | U0; Zustellung und Anzeige: O-04. |
| SS-023 | Der Host MUST den maßgeblichen Verlauf seines Channel-Chats halten. | U3. |
| SS-024 | Die App MUST jede Nachricht nach Ablauf ihrer individuellen TTL aus dem verfügbaren Chat-Verlauf entfernen. Kostenlose Hosts bieten 24h, 7d und 30d; Supporter-Hosts zusätzlich 90d, 180d und 360d. | U66/U126: Host-Wahl gilt für neue Nachrichten, Standard 24h; frühere Ablaufzeiten bleiben erhalten. Lesen eines längeren Verlaufs erfordert keinen Kauf. Fristbeginn und Bereinigung: O-04; Lizenzablauf und Kompatibilität der Erweiterung: O-23. |
| SS-026 | Ein Client MUST automatisches Beitreten für jeden Channel getrennt einschalten können. | U4; mehrere eingeschaltete Channels: O-02. |
| SS-027 | Bei automatischem Beitritt, App-Neustart und Wiederverbindung MUST die App den letzten maßgeblichen Sendezustand einschließlich Stummschaltung, Sendemodus und bestehender PTT-Freigabe wiederherstellen. | U4/U18; spätere bekannte Zustandsänderungen gehen älteren vor. Erstzustand und Konflikte: O-02/O-10. |
| SS-028 | Die App MUST Chatnachrichten mit Markdown für Textformatierung, Überschriften, Listen, Zitate, Inline-Code, Codeblöcke und Links darstellen können. | U5/U6; Dialekt und Randfälle: O-09. |
| SS-029 | Die App MUST Links im normalen Nachrichtentext auch ohne explizite Markdown-Linksyntax automatisch klickbar darstellen. | U5; Erkennungsregeln und Ausnahmen: O-09. |
| SS-031 | Der eigene Host MUST für andere Teilnehmer weiterlaufen können, während sein Besitzer einem anderen Sprachchannel beitritt. | U5; getrennte Host- und Teilnehmerrolle, übrige Kanalzustände: O-08. |
| SS-032 | Der Host MUST noch nicht abgelaufene Nachrichten lokal über App-Neustarts hinweg erhalten, ohne deren ursprünglichen Ablaufzeitpunkt zu verlängern. | U6; Bereinigung und Uhrverhalten: O-04. |
| SS-033 | Die App MUST Markdown-Tabellen im Chat darstellen können. | U6; Dialekt und Darstellung: O-09. |
| SS-034 | Die App MUST Bilder innerhalb von Chatnachrichten darstellen können. | U6; Herkunft, Übertragung und Lebensdauer: O-09. |
| SS-035 | Die App MUST Push-to-Talk anbieten, bei dem der Nutzer die Sprachübertragung durch Halten und Loslassen einer Taste steuert. | U8; Tastenbelegung, Hintergrundbetrieb und Vorrangregeln: O-10. |
| SS-036 | Die App MUST Sound-to-Talk anbieten, das die Sprachübertragung abhängig von erkannter Mikrofonaktivität automatisch startet und beendet. | U8; Sprachaktivität, Empfindlichkeit und Nachlauf: O-10. |
| SS-037 | Die App MUST die Push-to-Talk-Sendefreigabe eines ausgewählten Mikrofonrechners in dessen aktuellem Sprachchannel von einem anderen eigenen Rechner im lokalen Netz aus steuerbar machen. | U8/U9; Zielauswahl und Fehlerverhalten: O-10. |
| SS-038 | Der Steuerrechner MUST Fern-PTT ohne eigenen Channel-Beitritt auslösen können. | U9. |
| SS-039 | Jede Fern-PTT-Tastenbelegung MUST genau einen ausgewählten Mikrofonrechner steuern. | U9; kein gleichzeitiges Auslösen mehrerer Zielrechner durch dieselbe Belegung. |
| SS-040 | Fern-PTT und Fernbedienung MUST eine vorherige explizite Freigabe des Steuergeräts am Ziel voraussetzen. | U63 ersetzt den clientseitigen Pairing-Ablauf aus U9/U42; unabhängig von Channel-Zugang. |
| SS-041 | Nach einer Unterbrechung MUST die Fern-PTT-Verbindung automatisch ohne erneute Freigabe wiederhergestellt werden, sobald der gekoppelte Mikrofonrechner wieder erreichbar ist. | U9/U18; Wiederherstellung der Verbindung und des letzten Sendezustands: O-10. |
| SS-042 | Die App MUST auf macOS, Windows, Linux, Android und iOS denselben Funktionsumfang und dieselben Verhaltensregeln für Hosting, Channel-Teilnahme, Chat, Audioverarbeitung und Sendesteuerung einschließlich Fern-PTT anbieten. | U11/U12; Desktop zuerst. SS-159 regelt Supporter-Extras. Apple-Store-Builds enthalten kein Radio (SS-079 bis SS-081, [Store-Umfang](../app-store/metadata.md)). Eingabe, Systemintegration und Hintergrundverhalten: O-06/O-11. |
| SS-043 | Die App MUST ihre OS-Anbindungen auf benötigte Plattformdienste begrenzen und die Client-Zugangsregeln ohne OS-Adressbuchabgleich verwalten. | U16; geschützte Speicherung von Geheimnissen darf OS-Dienste nutzen. |
| SS-044 | Ein Desktop-Host MUST neue Client-Anfragen ein- und ausschalten können; die Option ist standardmäßig eingeschaltet. | U16/U20; ausgeschalteter Zustand: SS-063. Headless folgt SS-154. |
| SS-045 | Ein noch nicht bestätigter Client MUST bei eingeschalteter Option eine Beitrittsanfrage an den Host senden können, sobald seine Wartezeit abgelaufen ist. | U16; Zustände und Fehler: O-01. |
| SS-046 | Der Host-Besitzer MUST eine zulässige Client-Anfrage bestätigen oder ablehnen können. | U16/U86; Footer mit Approve und Inspect. Inspect zeigt Name, Avatar, authentisierte Geräte-ID, beobachtete IP sowie optional angekündigten Channel und Dienstport. Angegebene Namen/Dienstangaben sind keine verifizierte Personenidentität. Bei Rücknahme der Anfrage schließt sich Inspect; eine alte Freigabeaktion darf keine andere Anfrage bestätigen. |
| SS-047 | Der Host MUST seine Bestätigung oder Ablehnung für den zugehörigen Client über App-Neustarts speichern. | U16/U22; schließt Vorabfreigaben ein. Client-Identität, Änderung und erneute Anfrage nach Ablehnung: O-01. |
| SS-048 | Der Host MUST wiederholte Anfragen eines Clients mit zunehmenden Wartezeiten bis zur nächsten zulässigen Anfrage begrenzen. | U16; Beginn, Wachstum, Grenze und Rücksetzung: O-01. |
| SS-049 | Der Client MUST die vom Host vorgegebene Wartezeit bis zu einer erneuten zulässigen Anfrage verständlich anzeigen. | U16; verbleibende Zeit und Zustandsgrund: O-01. |
| SS-050 | Der Host MUST verfrühte oder als Spam erkannte Anfragen unmittelbar automatisch ablehnen, ohne den Host-Besitzer zu benachrichtigen. | U16; keine manuelle Warteschlange; belastbarer Spam- und Ressourcenvertrag: O-01. |
| SS-051 | Der Host MUST empfangene Channel-Chatbilder vor Speicherung und Verteilung isoliert dekodieren und ohne übernommene Metadaten neu kodieren. | U51 ersetzt die Senderbereinigung aus U17/U46 für Channel-Chats. Sender übertragen begrenzte Quelldaten ohne Dateivorschau; Empfänger prüfen das kanonische PNG und rendern es nur zur Anzeige. Bei Bereinigungsfehler keine Verteilung des Originals. Private Bilder folgen U165/SS-177, da der Relay-Host deren Inhalt nicht entschlüsseln darf. |
| SS-052 | Die Bild-Neukodierung MUST vorhandene Transparenz erhalten. | U17; PNG als vorgeschlagenes Austauschformat, genaue Formatregeln: O-09. |
| SS-053 | Die App MUST Chatnachrichten und Bildanhänge Ende-zu-Ende für den vertrauenswürdigen Host und die berechtigten Empfänger des 1:N-Channels verschlüsseln, sodass jeder berechtigte Empfänger die für ihn freigegebenen Inhalte entschlüsseln kann. | U17/U20/U21; kein Schutzversprechen gegenüber dem berechtigten Host. Medienumfang, Mitgliedschaft und Schlüsselverwaltung: O-12. |
| SS-054 | Der Host MUST neben Client-Referenzen die für seine Schlüsselverwaltung erforderlichen Verschlüsselungszustände über Neustarts geschützt erhalten. | U17/U21; autonome Historienfreigabe, atomare Wiederherstellung und Schlüsselwechsel: O-12. |
| SS-055 | Die Audioeinstellungen MUST den aktuellen Mikrofon-Eingangspegel sichtbar darstellen. | U19; Roh-/verarbeitetes Signal unterscheiden: O-07. |
| SS-056 | Die Audioeinstellungen MUST das Frequenzspektrum des Mikrofons zur manuellen Einstellung der Sprachfilter sichtbar darstellen. | U19/SS-010; Filtertypen und Wirkung: O-07. |
| SS-057 | Die Audioeinstellungen MUST dynamische Hinweise auf die von der Verarbeitung geschätzten Hauptstimmanteile beziehungsweise relevanten Frequenzen anzeigen. | U19; Schätzung kenntlich machen; keine Zusage sicherer Sprecheridentität aus Frequenzen allein. O-03/O-07. |
| SS-058 | Die App MUST Echounterdrückung pro Mikrofon mit Auto als Standard und einem manuellen Stärkeregler anbieten. Verschieben schaltet auf manuell, 0 deaktiviert, Auto stellt die adaptive Grundeinstellung wieder her. Wenn verfügbar und erlaubt, dient der digitale Mix des gewählten Ausgabegeräts als Referenz, sonst die eigene App-Wiedergabe. Die aktive Referenz MUST erkennbar sein. | U19/U119/U133/U151; manuell 50 % entspricht den adaptiven Standardparametern. Prozentwerte bezeichnen die relative Stärke, keinen gemessenen Wirkungsgrad. Vorher deaktivierte Profile bleiben deaktiviert. Gerätemix nur lokal verarbeiten, niemals speichern oder senden; nicht zusätzlich dieselbe App-Ausgabe einspeisen. Nach Gerätewechseln oder Referenzlücken den alten Zustand verwerfen. Unabhängige Raumstimmen und Lautsprecher anderer Rechner sind nicht automatisch erfasst. Referenzpfad und Wirkung: O-03/O-05. |
| SS-059 | Sound-to-Talk MUST einen sichtbaren Schwellwertregler mit manuellem Eingriff und automatischer Anpassung anhand des eingehenden Tons anbieten. | U19; Anzeige, Anpassungsverhalten und Sprachbeginn/-ende: O-07/O-10. |
| SS-060 | Pro Gerät MUST genau ein Sprachchannel gleichzeitig aktiv gewählt sein können. | U18; kein erzwungener Beitritt, unabhängiges Hosting bleibt nach SS-031 möglich. |
| SS-061 | Bei mehreren erreichbaren Channels mit eingeschaltetem Auto-Beitritt MUST die App den zuletzt gewählten passenden Channel bevorzugen. | U18; Verhalten ohne eindeutigen bisherigen Kandidaten: O-02. |
| SS-062 | Nach manuellem Verlassen eines Channels MUST die App automatische Beitrittsversuche zu diesem Channel bis zum nächsten App-Start pausieren. | U18/U49; die gespeicherte Auto-Beitritt-Einstellung bleibt erhalten. |
| SS-063 | Bei ausgeschalteter Anfragen-Option MUST der Desktop-Host neue, noch nicht bestätigte Clients vom Beitritt ausschließen und bereits bestätigte Clients weiterhin unter den geltenden Zugangsbedingungen zulassen. | U20/U22; auch ohne Anfrage vorab bestätigte Clients sind berechtigt. |
| SS-064 | Ein neu bestätigter Teilnehmer MUST die noch nicht abgelaufenen Nachrichten der vorhandenen Historie einschließlich Bildanhängen vom Host erhalten und entschlüsseln können, auch wenn sonst kein Teilnehmer anwesend ist. | U20/U21; kein Neustart der TTL, Schlüsselbereitstellung: O-04/O-12. |
| SS-065 | Der Host-Besitzer MUST ein anderes Gerät, auch wenn es selbst einen Channel hostet, ohne vorherige Beitrittsanfrage für den eigenen Channel freigeben können. | U22; dieselbe Client-Freigabe wie nach bestätigter Anfrage, auch bei ausgeschalteter Anfragen-Option. Geräteauswahl und Identitätsbindung: O-01. |
| SS-066 | Die App MUST Eingabeeinstellungen einschließlich Stimme, Frequenzfiltern und Sprachaktivierung pro Eingabegerät über App-Neustarts speichern. | U23; U37 nimmt die Sprechtaste aus der Geräteprofilbindung aus, siehe SS-087. Stimmprofildaten: O-03; Gerätezuordnung: O-05; Sendezustand: O-10. |
| SS-067 | Die App MUST Ausgabeeinstellungen einschließlich Wiedergabelautstärken pro Ausgabegerät getrennt von Eingabeeinstellungen über App-Neustarts speichern. | U23; Eingabe und Ausgabe desselben Headsets haben getrennte Einstellungen. Gerätezuordnung: O-05. |
| SS-068 | Beim Wechsel des verwendeten Ein- oder Ausgabegeräts MUST die App dessen gespeichertes Profil für die betreffende Richtung aktivieren, auch bei einem Wechsel des tatsächlichen Systemstandardgeräts. | U23; bei Rückkehr das bisherige Profil wiederverwenden; "Systemstandard" besitzt kein geräteübergreifendes Profil. O-05. |
| SS-069 | Für ein bisher nicht eingerichtetes Ein- oder Ausgabegerät MUST die App eigene justierbare Einstellungen anbieten, ohne die Anpassungen des vorherigen Geräts automatisch als dessen Profil zu übernehmen. | U23; Ausgangswerte und Ersteinrichtung: O-05/O-07; kein vorgeschriebener Kalibrierungsdialog. |
| SS-070 | Die App MUST mit ihrem projektspezifischen Quellcode als Open-Source-Software unter GPL-3.0-only veröffentlicht werden. | U24/U125; umfasst gemeinsamen Kern und eigene Plattformanbindungen. U125 löst die unter U26 vertagte Lizenzentscheidung; Drittanbieterrechte und Quellbereitstellung bleiben zu beachten. |
| SS-071 | Die grundlegende Audiobedienung MUST ohne Kenntnis von Frequenzbereichen oder Dezibel möglich sein; Bedienelemente beschreiben ihre hörbare Wirkung in Alltagssprache. | U28; wenige verständliche Eingriffe sind das Ziel. Konkrete Aufteilung und Automatikverhalten: O-07. Bestehende manuelle Einstellmöglichkeiten nach SS-010/SS-055 bis SS-059 bleiben erhalten. |
| SS-072 | Opening audio settings or their input visualization MUST preserve the current transmission and playback state. Explicit tone tests MUST temporarily restrict transmission. | U173 supersedes the settings-only restriction in U30/U31. Preserve explicit mute, deafen and PTT state while controls are adjusted. An input preview is not a tone test. |
| SS-073 | Während dieser temporären Sendesperre MUST die App anderen Teilnehmern den Nutzer als nicht verfügbar anzeigen. | U30/U31; Testinhalt wird nicht als Sprache übertragen. |
| SS-074 | Nach Ende aller temporären Sendesperren MUST der letzte gewünschte Sendezustand wieder wirksam werden; ausdrückliche Änderungen während der Sperre ersetzen den vorherigen Wunsch. | U31 in Verbindung mit SS-027; die temporäre Sperre überschreibt keinen gespeicherten Stumm-/PTT-Zustand. |
| SS-075 | Jeder empfangende Client MUST die Wiedergabelautstärke jedes empfangenen Sprach- und Musikstroms unabhängig dynamisch ausgleichen können. | U30/U82; lokal pro Quelle vor dem Mischen, standardmäßig aktiv. Persönliche Absenkung erfolgt danach. Host-Verteilung und andere Empfänger bleiben davon unverändert. Messbare Grenzen und Hörwirkung nach O-03/O-06. |
| SS-076 | Der Client MUST eine eigene Gesamtlautstärke des Sprachchats anbieten. | U30/U148. Getrennt von Mikrofonverstärkung, Musik/Bildschirmton und App-/Bot-Tönen, pro Ausgabegerät nach SS-067. Bewusste Personenlautstärke nach SS-009 wird nach dem automatischen Ausgleich angewendet. |
| SS-077 | Der Host-Besitzer MUST den Anzeigenamen seines Channels ändern können, ohne dessen Identität oder Freigaben zu ersetzen. | U30; Anzeigename ist kein Zugriffsschlüssel. |
| SS-078 | Ein Nutzer MUST seinen im Sprachchat angezeigten Namen ändern können, ohne seine Geräteidentität oder Freigaben zu ersetzen. | U30; technische Validierung am Eingaberand, keine erzwungene Einmaligkeit von Anzeigenamen. |
| SS-079 | Der Host-Besitzer MUST eine Liste von Radio-Stream-URLs anlegen, anzeigen, ändern und Einträge löschen können. | U30/U69. Für SS-079 bis SS-081 gilt die Plattformgrenze aus SS-042. |
| SS-080 | Der Host-Besitzer MUST einen Radioeintrag auswählen und dessen Wiedergabe im Channel starten und stoppen können. Der vorhandene System-Bot übernimmt die Wiedergabe und bleibt von menschlichen Mitgliedern unterscheidbar. | U81 ersetzt den getrennten Musik-Bot aus U30. Botdarstellung nach O-18; der lokale Musikregler bleibt unabhängig von Stimmen. |
| SS-081 | Bei unbeabsichtigtem Abbruch eines laufenden Radiostreams MUST der Host die Verbindung zur ausgewählten Quelle erneut versuchen; bewusstes Stoppen oder Wechseln beendet alte Versuche. | U30/U70; Wiederverbindungsstatus sichtbar. Nach App-Neustart die zuvor laufende Station fortsetzen. |
| SS-084 | Im PTT-Modus MUST eine gehaltene lokale oder gekoppelte entfernte Sprechtaste die Sendefreigabe erhalten, solange mindestens eine der maßgeblichen Tasten gehalten ist; ausdrücklich gesetzte Stummschaltung MUST alle sperren. | U35/U36; temporäre Sperren nach SS-072 bleiben zusätzlich wirksam. |
| SS-085 | Eine manuelle Änderung der Sprachschwelle MUST deren automatische Anpassung ausschalten und den gewählten Wert beibehalten, bis der Nutzer die Automatik ausdrücklich wieder einschaltet. | U35; gerätegebundene Speicherung nach SS-066. |
| SS-086 | Ein Mikrofonrechner MUST mehrere gleichzeitig gekoppelte Fern-PTT-Steuerrechner unterstützen und ihre Freigaben gemäß SS-084 gemeinsam berücksichtigen. | U36; jede Tastenbelegung behält genau ein Mikrofonziel nach SS-039. |
| SS-087 | Ein Wechsel des Eingabegeräts MUST die bestehende PTT-Belegung und gehaltene Sendefreigabe beibehalten, ohne einen erneuten Tastendruck zu verlangen. | U37; ersetzt die frühere PTT-Profilbindung in SS-066. Stummschaltung, temporäre Sperren und neuere Eingaben bleiben nach SS-027/SS-074/SS-084 wirksam. |
| SS-088 | Ein Client MUST einen Host ohne Discovery durch Eingabe einer IP-Adresse mit optionalem Port anfragen können; ohne Portangabe gilt der Standardport. | U38; gleiche Anfrage-, Passwort- und Freigaberegeln wie bei gefundenen Hosts. Erreichbarkeit, Identitätsbindung und Netzumfang: O-14. |
| SS-089 | Ein Host-Besitzer MUST ein erreichbares Client-Gerät ohne dessen vorherige Anfrage durch Eingabe seiner IP-Adresse mit optionalem Port vorab freigeben können; ohne Portangabe gilt der Standardport. | U38; Berechtigung bleibt an die bestätigte Geräteidentität gebunden. Ein anderer Rechner unter später gleicher IP übernimmt diese Freigabe nicht. O-14. |
| SS-090 | Die App MUST sprechende Teilnehmer durch animierte Avatare darstellen können, deren Bewegungen neben dem Mund auch Kopf oder Körper umfassen. | U39/U40; zunächst 2D als einfachere Umsetzung. Ausdrucksautomatik unter O-15. Memoji und Spielporträts sind Inspiration, keine Asset- oder Kompatibilitätsvorgabe. Bei leerem Verlauf des verbundenen Sprachchannels zeigt der Chat eine scrollbare Galerie mit Namen. Lokale Join/Leave-Hinweise verdrängen sie nicht. Der Composer bleibt verfügbar. Eine kompakte Sprecherzeile am Sprachfooter zeigt auch beim Lesen anderer Chats alle gerade Sprechenden, bei Platzmangel horizontal scrollbar. Die bestehende Teilnehmerliste und Inspect bleiben über die Anzahl beziehungsweise einen Teilnehmer erreichbar. Die Reihenfolge bleibt stabil, kurze Sprechpausen werden 240 ms überbrückt, Stummschalten und Austritt beenden die Anzeige unmittelbar. Namen, Statussymbol und Rahmen ergänzen Farbe und bleiben bei ausgeschalteter Animation sichtbar. Gilt gleichermaßen für SquadSpeak, TS3, Mumble und Fernsteuerung. Bei ausschließlich lokalen Join-/Leave-Hinweisen erhält die Teilnehmeransicht höchstens 40 Prozent der nach dem Eingabefeld verfügbaren Chathöhe. Der Verlauf erhält den größeren Rest; die Avatare passen sich an. |
| SS-091 | Das Projekt MUST ein dauerhaftes, reproduzierbares Audiotestset mit getrennten Sprach- und Störquellen sowie dokumentierten Mischverhältnissen enthalten. | U41/U43; viele verschiedene Stimmen und Musikrichtungen, Geräusche, Herkunft und Nutzungsrechte. Relative Störlautstärke und absoluter Eingangspegel variieren unabhängig. Automatische Filtervergleiche zeigen Sprachverlust und Störminderung getrennt; keine Gleichsetzung mit Hörabnahme. A-36. |
| SS-092 | Der Sprachfilter MUST standardmäßig alle Stimmen erhalten und alternativ einen ausdrücklich gewählten Modus für die eingelernte Hauptstimme anbieten. | U42/U124; der Hauptstimmenmodus folgt nach dem ersten Release. Rauschminderung und Stimmtrennung sind verschiedene Fähigkeiten. Speicherung des Stimmprofils und Wirksamkeitsnachweis unter O-03. |
| SS-093 | Der Host-Besitzer MUST Teilnehmer seines Channels entfernen, nach Geräteidentität sperren und diese Sperre wieder aufheben können. | U50; gilt unabhängig von seiner eigenen Channel-Teilnahme. U51: Kick lässt bestehenden Zugang erhalten und stoppt den unmittelbaren automatischen Wiederbeitritt; Bann gilt persistent bis zum Entsperren. Bestehende Freigaben bleiben beim Entsperren erhalten. |
| SS-094 | Die Hauptansicht MUST gespeicherte Channels, ihre Teilnehmer und den geöffneten Chat eindeutig zuordnen und bestehende Channel-Aktionen erhalten. | U52/U55/U147/U157; Entdeckung über Plus, Entfernen und Auto-Beitritt am Eintrag. Group by stable physical-device identity, label with the host owner profile name, and keep the local host group first, then sort foreign host groups and channel names alphabetically with stable identity tie-breaks. Authenticated rosters carry an optional ownerName string. Headless hosts send their configured server display name without creating a personal user. An empty string denotes an unavailable name. Missing fields remain compatible with older peers. Name changes update every saved channel for that device and persist offline. Before approval and when no owner name is known, use the saved endpoint or the translated "This device" for the local host. Joining changes status, never presentation order. U177 replaces inline expansion with one persistent conversation pane. A single click opens chat. Touch, compact windows and the active voice room respond immediately. For another room on a wide desktop, the system double-click interval distinguishes opening chat from joining voice. Compact windows show Join in the conversation, including empty online channels. Returning to the list preserves voice, drafts and reading position and restores keyboard focus to the previous channel. Auto-join priority is unchanged. Radio state is visible only after access approval and uses the existing authenticated roster. U176 adds disclosure controls per host. U177 omits the redundant header for a known single-channel host, including one with private conversations, and preserves the hierarchy while filtering. A private-chat search retains the single channel as its host context. That root entry aggregates unread status when it also represents its host. Collapsing hides navigation entries without disconnecting or clearing drafts. A conversation already visible in the separate pane remains readable. Hidden messages are not marked read. Keep the host name, protocol symbol, active voice indicator and unread state visible. Host groups start collapsed. Preserve explicit expansion across chat/list navigation and roster updates for the lifetime of the view, and discard it when the host disappears. A new app session starts collapsed again. Search temporarily reveals matching contents and disables disclosure until the query is cleared, without overwriting that state. Host names remain selectable. |
| SS-095 | Die App MUST bei erfolglosem Auto-Beitritt weitere aktivierte und nicht manuell pausierte gespeicherte Channels versuchen; ohne Kandidaten bleibt sie unverbunden. | U51; Identitäts-, Passwort- und Bannfehler dürfen keine Endlosschleife erzeugen. |
| SS-096 | Die Hauptansicht MUST Mikrofon-stumm und Ausgabe-aus durch unterscheidbare Symbole mit zugänglichen Namen und Tooltips zeigen. | U52; allgemeine Lautstärke und Fernkopplung liegen in Einstellungen, seltene Personenregler im Kontextmenü. |
| SS-097 | Die App MUST standardmäßig englische Oberflächentexte verwenden. Neue persönliche Profile und der erste eigene Channel MUST einmalig einen kreativen, editierbaren Zufallsnamen erhalten und diesen lokal speichern. | Bestehende und migrierte Namen bleiben unverändert. Englische Eigennamen aus kuratierten Wortlisten, unabhängig von Geräteidentität und Zugangsrechten. Zusätzliche Supporter-Channels entstehen ausschließlich einzeln nach Eingabe eines Namens. Übersetzbare Bedientexte über Qt-Übersetzungsfunktionen. |
| SS-098 | Die App MUST einen Katalog mit mindestens 20 freundlichen Fantasy-/Sci-Fi-Avataren darstellen; die ersten zehn sind kostenlos wählbar, weitere Katalog-Avatare benötigen Supporter. Die Zustände Sprechen, Stumm, Ausgabe-aus und Schlaf MUST jeweils mindestens drei zufällig abwechselnde Animationen unterstützen. | U53/U86/U88/U95/U121/U142; eigene Uploads gehören nicht zum ersten Release. Die Auswahlgrenze betrifft das eigene Profil, nicht die Darstellung fremder Avatare. Die normale Auswahl zeigt nur verfügbare Figuren. Zusätzliche Figuren erscheinen als farbige Vorschau im Supporter-Bereich; Graustufen bleiben Offline-Mitgliedern vorbehalten. Genau eine horizontale Reihe, in beiden Richtungen zyklisch ohne Ende. Scrollen/Wischen ändert die Auswahl nicht; Klick oder Tastaturbestätigung übernimmt sie. Nur ein begrenzter sichtbarer Ausschnitt plus kleiner Cache wird instanziert. Avatar-Bewegung ist als An, Aus oder System wählbar. System ist der Standard und folgt der Systemeinstellung. An übersteuert nur für Avatare die reduzierte Bewegung, Aus erhält Standbilder, Sprechrahmen und Statusanzeigen. Bisheriges An wird als System, bisheriges Aus als Aus übernommen. Erlischt die Freischaltung, bleibt die Auswahl gespeichert und ein deterministisch zugeordneter kostenloser Ersatz wird angezeigt (U105). Erneute Freischaltung stellt die gespeicherte Figur wieder her, sofern der Nutzer zwischenzeitlich keine andere gewählt hat. |
| SS-099 | Die App MUST Sprechen durch den Rahmen des Teilnehmerporträts und beim eigenen Sprechen durch ein geändertes Tray-Symbol darstellen. | U53; maßgeblich sind tatsächlich freigegebene und empfangene Sprachframes. |
| SS-100 | Die App MUST unterscheidbare Ereignistöne für Beitritt, Austritt, Kick, Bann und Bot-Ankündigungen anbieten. | App-Tonlautstärke und Ereignistöne steuern die Wiedergabe unabhängig von Mikrofon- und Sprach-Ausgabestummschaltung. Alle betroffenen Zuhörer hören Kick/Bann ohne zusätzlichen normalen Austrittston. TS3 und Mumble verwenden dieselben Beitritts-/Austrittstöne. Initiale Teilnehmerlisten, unveränderte Teilnehmer-IDs und Änderungen fremder Sprachchannels erzeugen keine Teilnehmertöne. Optionales Bot-Vorlesen ersetzt den passenden nativen Ton, ohne externe Ereignistöne zu unterdrücken. Verlassen erzeugt einmal einen lokalen Hinweis und Austrittston. Beenden trennt die Provider-Verbindung sauber. |
| SS-101 | Während Fernmodus MUST das Steuergerät seine eigene Channel-Teilnahme beenden und weiteren eigenen Beitritt verhindern. | U54; unabhängiges Hosting bleibt erhalten. |
| SS-102 | Ein ausdrücklich berechtigtes Steuergerät MUST die Channel-Ansicht des Ziels sehen und dort Channel-Wechsel, Chat, Mikrofon und Ausgabe steuern können. | U54; Aktionen werden am Ziel ausgeführt, keine Übernahme von Identitätsschlüsseln und keine Administration. |
| SS-103 | Bestehende reine PTT-Kopplungen MUST vor zusätzlichen Fernbedienungsrechten am Ziel ausdrücklich erweitert werden. | U54; mehrere berechtigte Steuergeräte bleiben zulässig, ihre Sprechtasten wirken gemeinsam. |
| SS-104 | Die Einstellungen MUST getrennte optionale Tastenzuordnungen für lokale und entfernte PTT anbieten. | U54; die jeweils inaktive Betriebsart sendet keine eigenen Sprachdaten. |
| SS-105 | Ein Gerät MUST mehrere authentifizierte Text-/Mitgliederverbindungen unabhängig von seiner einzigen Sprachverbindung verwenden können. | U56; identische Gerätefreigabe und Passwortprüfung, kein Mikrofon-/Ausgabewechsel beim Öffnen eines Chats. Fernmodus beendet auch eigene Textverbindungen. |
| SS-106 | Vor erfolgreicher Zugangsprüfung MUST die Channel-Vorschau ausschließlich den Channel-Namen und den eigenen Zugangsstatus zeigen. | U56; keine Teilnehmerdaten oder Historie. Entzug löscht die bisher empfangene Ansicht. |
| SS-107 | Chat-Historie MUST mit der neuesten begrenzten Seite öffnen und ältere Seiten ausschließlich bei entsprechender Navigation laden. | U57; Cursor, Seiten- und Speichergrenzen gelten auch in der Fernansicht. Große Bilder werden separat bei Sichtbarkeit angefordert. Ablaufzeiten bleiben unverändert. |
| SS-108 | Channel-Liste, Mitglieder und Chat MUST in einer gemeinsamen Ansicht erreichbar sein. | U57; einfacher Klick öffnet Text, Doppelklick wechselt Sprache. Eigene Channels tragen ein Haus-Symbol, der aktive Sprachchannel ein Kopfhörer-Symbol und eine Kontur. Beide Zustände sind unabhängig voneinander, vom geöffneten Chat und von Stummschaltung erkennbar, auch bei eingeklappten Channels. Tooltips und zugängliche Namen erklären die Symbole. Im Fernmodus beziehen sie sich auf das gesteuerte Gerät. Die Porträtgruppe neben dem Channel-Namen beziehungsweise +N öffnet eine scrollbare Mitgliederliste, in der alle Teilnehmer erreichbar sind. Im Chat erscheint keine zweite Mitgliederreihe. |
| SS-109 | Die Hauptansicht MUST ohne eigene Kopfzeile auskommen und Sprachverbindung von reinem Chat unterscheiden. | Add, Settings und Suche liegen im Footer. Dieser zeigt den tatsächlichen Sprachchannel und öffnet dessen eingebettete Details. Die Channel-Taste füllt die verbleibende Breite zwischen den Symbolbuttons aus, bei unveränderter Höhe. Lange Namen werden bei Platzmangel gekürzt. Im eigenen Büro ohne Sprachverbindung öffnet der neutrale Raumname das Menü mit „Beitreten“. Außerhalb des Büros zeigt der Footer ohne Sprachverbindung „Not connected“. Die aktive Sprachverbindung erhält Akzentfarbe. Ein abweichender erreichbarer Textchat zeigt „Chat only“, ein nicht erreichbarer Chat „Not connected“. Farbe ist nie die einzige Zustandsinformation. Die gesamte Chatfläche ist bei aktiver Sprachverbindung in Akzentfarbe eingefärbt, sonst neutral grau. Sie hat keinen zusätzlichen Rahmen. Join bleibt direkt am geöffneten Chat erreichbar. Leave steht als X oben rechts im verbundenen Chat und verwendet weiterhin die Bestätigung beim Verlassen eines laufenden Spiels. Stationsuche und Bildschirmfreigabe liegen mit Symbolen im Chat-Plusmenü. Bei laufendem eigenen Radio stehen davor Zurück, Stopp und Vor als Symboltasten. Sie wechseln durch dieselbe ungefilterte Stationsliste wie die Suche und laufen an den Enden um. Entfernen bleibt getrennt am Ende. Leave ist außerdem im Tray erreichbar. Kein eigenes Profilporträt im Footer. Der Fernmodus benennt das gesteuerte Gerät und verwendet dessen Zustand. Nach einem ausdrücklich ausgelösten Austritt wechselt die Ansicht zur Channel-Liste, auch bei Fernsteuerung und über das Menüleisten-/Tray-Menü. Der Textchat mit Verlauf und Entwurf bleibt erhalten. Eine abgebrochene Spiel-Austrittsbestätigung führt nicht zur Channel-Liste. |
| SS-110 | Eine unbekannte, gültige Avatar-ID MUST ohne Verbindungs- oder Ladeabbruch durch einen stabil bestimmten vorhandenen Avatar dargestellt werden. | U60; Referenz in gültiger Historie erhalten, keine Datei aus dem Netz nachladen. |
| SS-111 | Ein als offline bekannter Chat-Absender MUST mit unbewegtem grauem Schlafporträt erscheinen. | U60; reine Textteilnahme ist online. Alte Hosts ohne Online-Liste erzeugen keine erfundene Offline-Anzeige. |
| SS-112 | Die App MUST die Audioqualität bei Verbindungsengpässen ausschließlich für den betroffenen Empfänger automatisch anpassen und die angewendete Stufe anzeigen. | U59/U62; gesunde Empfänger erhalten die ursprünglichen Pakete. |
| SS-113 | Eigene Nachrichten MUST rechts erscheinen; Name und Avatar früherer Nachrichten MUST nach einer authentisierten Profiländerung aktualisiert werden. | U62; Inhalt, Senderidentität, Reihenfolge und individuelle TTL bleiben unverändert. |
| SS-114 | Name, Avatar und Kleidung MUST im Kleiderschrank im gemeinsamen Seitenpanel bearbeitbar sein. Eingabe und Ausgabe bleiben in den Einstellungen. | [Office rooms](#office-rooms) ersetzt die frühere Profilauswahl in den Einstellungen. Nur ausdrückliche Tontests setzen die temporäre Sendesperre (U173). |
| SS-115 | Die App MUST ohne Begrüßungsseite direkt das eigene Büro öffnen. Räume und Chat bleiben im gemeinsamen Panel erreichbar. | [Office rooms](#office-rooms) beschreibt den Start ohne Sprachbeitritt. Der ausgewählte Textchat ist unabhängig vom aktiven Sprachraum. |
| SS-116 | Ein Host MUST berechtigten Clients Fernsteuerung anbieten; der Client MUST bei mehreren Angeboten das Ziel auswählen können. | U63; Angebote nur über authentisierte Verbindungen, Freigabe am Ziel durchgesetzt. Aktivierung schließt eigene Channel-Verbindungen; Widerruf sperrt die Aktionen und verwirft die Fernansicht. |
| SS-117 | Die App MUST Mikrofonzugriff beim Aufnahmeversuch anfragen, sofern der OS-Status unentschieden ist. | U63; nach Ablehnung Anleitung/Systemeinstellungen statt eines nicht möglichen erneuten Dialogversprechens. Die lokale Netzwerksuche unterliegt der OS-Netzwerkberechtigung. Auf macOS/iOS erklärt die Channelsuche kurz, den Systemdialog zu erlauben, und bietet einen direkten Zugang zu den Systemeinstellungen. Ein Netzwerkfehler allein wird nicht als nachgewiesene Ablehnung bezeichnet. |
| SS-118 | Der Nutzer MUST Light, Dark oder System als gespeicherte Darstellung wählen können. | U63; System folgt Änderungen der vom Betriebssystem gemeldeten Darstellung. |
| SS-119 | Nicht sprechende Avatare SHOULD zwischen kurzen Bewegungen mehrere Sekunden in wechselnden Posen ruhen. | U63/U68/U86/U136; zufälliger Beginn und Bewegungsumfang innerhalb ruhiger Zeitfenster, synchron pro Identität. Der System-Bot bewegt sich auch bei Musik selten. Offline-Porträts bleiben vollständig still und grau. Zeitgrenzen und Skalierung stehen im [Avatar-Vertrag](avatars.md). |
| SS-120 | Die Raumeinstellungen MUST Name, Anfragezugang, Passwortstatus und Dienstport anzeigen. Das Passwort selbst bleibt verborgen. | Name, Port, Passwort, Aufbewahrungszeit, Anfragen, Mitgliederrechte und Sperren bleiben mit den jeweiligen Rechten bearbeitbar. Auto-Beitritt und Lautstärke am Radio sind lokale Einstellungen. Siehe [Raumverwaltung](../development.md#remote-room-administration). |
| SS-121 | Eine gemeinsame Sprechtaste MUST lokal und im Fernmodus einzelne Tasten und gleichzeitig gehaltene Tastenkombinationen unterstützen. | U65/U163; Belegung erst nach Release speichern, Autorepeat ignorieren, nach Release eines Bestandteils nicht mehr gehalten. Löschen/Ändern bleibt bei stale Keyboard-Zustand möglich. |
| SS-122 | Der Host MUST einen Port von 1 bis 65535 speichern können. | U65; Standard 48763. Änderung gilt sichtbar nach App-Neustart, laufende Verbindungen bleiben erhalten. Ungültige Werte oder Speicherfehler verändern den gespeicherten Wert nicht. |
| SS-123 | Settings MUST Tabs und kurze Beschriftungen nutzen; destruktive Aktionen MUST rot und Checkboxen in Menüs rechts stehen. | U65; Beschriftung und zugängliche Namen bleiben erhalten. Im Fernmodus keine lokale Settings-/Nutzerbedienung. |
| SS-124 | Neue Mikrofonprofile MUST automatische Sprachaktivierung standardmäßig aktivieren. | U67; explizit gespeicherte Einstellungen bleiben pro Gerät erhalten. |
| SS-125 | Remote permissions MUST be manageable beside PTT in Input settings and through the existing member-menu shortcut. | U67, U160. One device-wide dialog includes connected clients across owned channels and disconnected controllers. It also offers allowed targets. No separate Remote tab or client-side pairing request. U163 replaces the separate remote binding with the normal PTT shortcut, configurable without a permission grant. |
| SS-126 | Konfigurierte PTT-Eingaben MUST benötigte und vom OS angebotene Berechtigungen automatisch anfordern. | U67; beim Aktivieren, Speichern einer Belegung und Start. Keine Abfrageschleife; auf Rückkehr nur prüfen. Ablehnung bleibt sichtbar. Keine erfundenen globalen Tastaturrechte auf iOS/iPadOS. |
| SS-127 | Die Input-Ansicht MUST Frequenzspektrum und Regler kompakt gemeinsam zeigen. | U68; gemessener Eingang, Signal nach Gain/Frequenzfiltern und konfigurierte Filterantwort klar unterscheiden. Pegelschwelle separat anzeigen. Auto je vorhandenem Regelverfahren; manuelles Verschieben der Sprachschwelle deaktiviert dessen Automatik. Keine erfundene automatische Gain-/Filteroptimierung. |
| SS-128 | Genau ein gespeicherter Channel MAY aufgeklappt sein; sein Chat MUST innerhalb seiner Channel-Fläche liegen. | U68; erneutes Auswählen klappt zu. Chat-Entwürfe, begrenzter Verlauf und getrennte Sprachverbindung bleiben beim Wechsel erhalten. Doppelklick tritt dem Sprachchannel bei. |
| SS-129 | Channel- und Chatporträts einer Person MUST bei gleichem Zustand synchron animieren und Sprache gleich anzeigen. | U68; tatsächlicher Pegel nur für den aktiven Sprachchannel. Leerlauf mit längeren Pausen; offline statisch grau; abgeschaltete Animation bewahrt die Sprechmarkierung. |
| SS-130 | Die Oberfläche MUST gemeinsame Größen-, Farb- und Radiusrollen für gleichartige Controls verwenden. | U69; vier Paletten mit Hell/Dunkel/System, sofortige Vorschau und lokale Speicherung. Kreise für Porträts und Indikatoren bleiben funktionale Ausnahmen. |
| SS-131 | Die App MUST eine persistente Sprachwahl anbieten und sämtliche gelieferten Sprachdateien auf Vollständigkeit, Platzhalter und Darstellung prüfen. | U70/U71/U78; Englisch bleibt Voreinstellung. U113 erlaubt technisch geprüfte Kataloge ohne vorgeschaltete muttersprachliche Abnahme; About bietet den Fehlerkorrekturweg. Der vollständige vereinbarte Sprachumfang bleibt verpflichtend. Sprachwechsel verändert keine Identität, Verbindungen oder Sendezustände. Arabische und Urdu-Oberflächen benötigen Rechts-nach-links-Darstellung. Technische Prüfung ersetzt keine sprachliche Abnahme. |
| SS-132 | Der Host MUST einen laufenden Radiosender nach App-Neustart automatisch fortsetzen. | U70; Stoppen, Löschen oder Wechseln beendet alte Wiederverbindungsversuche. Ein nicht verfügbarer eigener Host pausiert die Verteilung, ohne den gespeicherten Wiedergabewunsch zu löschen. |
| SS-133 | Ohne Unterstützung für globale Sprechtasten unter Linux MUST die App die Einschränkung anzeigen und Sprachaktivierung sowie PTT im eigenen Fenster weiter anbieten. | U73; keine Zusage globaler Tastenerkennung, wenn die Desktop-Anbindung fehlt. |
| SS-134 | Manuelle Endpunkte MUST DNS-Namen, IPv4 und IPv6 mit optionalem Port annehmen und den DNS-Namen bei Wiederverbindung erneut verwenden. | U74; die gespeicherte TLS-Geräteidentität bleibt verbindlich. Ein neuer DNS-Zielrechner erhält keine automatische Identitätsfreigabe. |
| SS-135 | Der Input-Tab MUST die Mikrofonvorschau beim Öffnen starten und beim Verlassen beenden. | U74/U31; die Sendesperre wird vor Beginn gesetzt, der vorherige Zustand anschließend wiederhergestellt. Geführte Aufnahme bleibt ein eigener ausdrücklich gestarteter Ablauf. |
| SS-136 | Frequenzkurven MUST erklärende Hover-Texte anbieten, deren Inhalt während Signaländerungen stabil bleibt. | U74; Wechsel durch Mausbewegung, Ausblenden beim Verlassen des Diagramms. Kein Versprechen einer Sprecheridentifikation aus Frequenzlinien. |
| SS-137 | Sprachbeitritt und Austritt MUST als lokale Hinweise erscheinen, ohne den gespeicherten Chatverlauf zu erweitern. | U75, 2026-11-10. Jeder Client erkennt Änderungen der beobachteten Teilnehmerliste. Initiale Listen und reine Profiländerungen erzeugen keine fremden Beitritte. Eigener erfolgreicher Beitritt und Austritt erscheinen ebenfalls. Maximal 160 Hinweise je besuchtem Channel bleiben nur im Arbeitsspeicher bis zum Schließen der App oder Entfernen des Channels. Sie erzeugen keine Ungelesen-Markierung und keine Lesebestätigung. Historienabfragen wiederholen sie nicht. Bestehende gespeicherte Join/Leave-Meldungen werden ausgeblendet und laufen regulär ab. Kick, Bann und Bot-Ankündigungen behalten Host-Speicherung und TTL. Fernsteuerung zeigt die Hinweise des gesteuerten Geräts innerhalb der bereits freigegebenen Ansicht. |
| SS-138 | --headless MUST ohne grafische Oberfläche, Mikrofonaufnahme, lokale Audioausgabe und eigenen Teilnehmer starten. | U76/U77; Hostverwaltung über lokale Terminaleingabe, vorhandene Zugangs- und Speicherregeln gelten weiter. Radio wird an Teilnehmer verteilt. U78: Terminalnachrichten verwenden den vorhandenen System-Bot mit Host-TTL und Markdown. Kein persönlicher Chat- oder Sprachbeitritt, auch nicht zum eigenen Channel. Verlauf wird seitenweise nach denselben Grenzen wie für Clients gelesen; Passwortänderungen werden erst nach erfolgreichem Speichern bestätigt und gelten beim nächsten Beitritt. Beide Aktionen unterstützen getrennte eigene Channels. Eine blockierte Ausgabeleitung darf die Channel-Verarbeitung nicht blockieren: begrenzte Puffer, geordnete Antworten, pausierte Befehlseingabe bis zur Ausgabe. Ein geschlossenes Ausgaberohr beendet den Prozess; quit wartet auf seine Antwort. |
| SS-139 | Die Sprachwahl MUST je Sprache genau einen technisch geprüften Katalog anbieten. | U74/U71/U78; Englisch verwendet en_GB für Gebietskonventionen, keine parallelen en_US/en_GB-Auswahlpunkte. Desktop-Hilfe und Startdiagnosen verwenden die gespeicherte Profilsprache; ungültige gespeicherte Felder nennen ihren stabilen JSON-Schlüssel. Ohne lesbare gültige Sprachwahl gilt beim Start Englisch. Ein fehlgeschlagenes Laden verändert keine Profildatei; Hilfe startet keine Dienste und sperrt kein Profil. |
| SS-140 | Das Hinzufügen-Panel MUST scrollbar sein und nur noch nicht in der Hauptliste vorhandene Hosts anbieten. | U77/U86/U109; Add als Aktion für Discovery und manuelle Adresse. Dienstsuche fasst gleiche IP/Port-Endpunkte zusammen; die Auswahl zeigt jeden noch nicht gespeicherten Channel einmal anhand seiner Channel-ID. Ein Dienst kann mehrere eigene Channels anbieten. Discovery verleiht keine Zugangsrechte und ändert keine TLS-Identitätsbindung. |
| SS-141 | Headless-Voreinstellungen MUST unabhängig von persönlichen Benutzer-, Audio- und GUI-Einstellungen funktionieren. | U77/U79/U86/U87; Host-Name, Dienstport, TTL, Freigaben, Banns und Passwort. Parameter > Umgebung > Properties > gespeicherte Werte. -f gibt die Datei vor; ohne -f zuerst application.properties, dann config/application.properties beim Programm. Headless-Zugang und requestsAllowed nach SS-154. --language, SQUADSPEAK_LANGUAGE und language in Properties/JSON wählen in derselben Priorität einen Katalog nach SS-139, ohne Desktop-Präferenzen zu laden; Standard Englisch. Hilfen und Diagnosen werden übersetzt, JSON-Feldnamen, Befehle und Enum-Werte bleiben stabil. Freigabe- und Bannlisten ergänzen den Bestand. Banns behalten Vorrang und werden nur durch ausdrückliches Entsperren entfernt. |
| SS-142 | Temporäre Nichtverfügbarkeit MUST gespeicherte Fernsteuerrechte erhalten. | U78; Headless und eigener Fernmodus machen ein Gerät vorübergehend nicht steuerbar. Berechtigte Clients erhalten getrennte Signale für Freigabe und Verfügbarkeit; inaktive Clients blenden das Angebot aus. Ein aktiver Controller wartet und verbindet sich automatisch wieder. Nur ausdrücklicher Entzug löscht Rechte. |
| SS-143 | Headless MUST auf Linux optional mit einer ausdrücklich gewählten geschützten Schlüsseldatei ohne Secret Service starten können. | U80; --identity-file, SQUADSPEAK_IDENTITY_FILE und identityFile folgen derselben Quellenpriorität. Atomisches Anlegen, validierter Besitzer und Dateirechte, kein Überschreiben vorhandener Schlüssel. Fehlerhafte oder verlorene Schlüssel ersetzen keine vorhandene Serveridentität. |
| SS-144 | Die Desktop-App MUST ein eigenes Logo als Anwendungs- und Paketicon mitliefern. | U81; freigegebenes Duo-Motiv vom 2026-10-15: Fuchs und kleiner Drache im Gespräch, mit lavendelfarbener Sprechblase auf dunklem Pflaumenton. Ein gemeinsames Bild dient als Quelle für PNG, ICNS und ICO. Die Menüleiste verwendet eine einfache einfarbige Sprechblase ohne Gesichtsdetails, als Kontur im Ruhezustand und gefüllt beim Sprechen. |
| SS-145 | Der Dialog zum Hinzufügen eines Channels MUST die lokale Suche um eine begrenzte Portspanne ergänzen. | U81; U83: TCP 48763-48783, Loopback und direkt angeschlossene private IPv4-Netze, höchstens 256 Adressen je Netz; nur bei offenem Hinzufügen-Dialog. U109: Ein Dienstendpunkt kann mehrere Channels liefern; doppelte Dienstendpunkte und bereits gespeicherte Channel-IDs bleiben ausgeschlossen. Manuelle DNS-/IP-Ziele außerhalb der Spanne bleiben erreichbar. |
| SS-146 | Systemmeldungen und Radio MUST denselben besonderen Bot verwenden; der Host kann dessen Anzeigenamen ändern. | U81; kein persönlicher Benutzer im Headless-Modus und kein zweiter Radiobot. Avatarzustände und abwechslungsreiche Animationen entsprechen den übrigen Avataren; laufende Musik erzeugt Sprechaktivität, Inaktivität führt zum Schlafzustand. U83: ausschließlich im Chat, ohne normalen Mitgliedseintrag; lokale Musiklautstärke im Channel-Menü. |
| SS-147 | Empfänger MUST Musik nach dem automatischen Pegelausgleich lokal unabhängig von Stimmen bis auf null absenken können. | U81/U82 ersetzt den bisherigen Verzicht auf Musik-Pegelautomatik. Die Automatik darf eine bewusste lokale Absenkung nicht ausgleichen. Der Wert gehört zum jeweiligen Ausgabeprofil. |
| SS-148 | Radio MUST einen vorbereiteten, überprüfbaren weltweiten Senderkatalog mit verschiedenen Musikrichtungen und fehlertoleranter Suche anbieten. | U81; eingebetteter Radio-Browser-Datenstand mit Quellen- und Prüfdatum. Offline-Suche nach Name, Land, Sprache und Genre; eigene Sender zuerst. Verzeichnisprüfung ist kein Versprechen aktueller Erreichbarkeit. Aktualisierung zunächst mit der App; kein automatischer Verzeichniszugriff und keine Übermittlung eigener URLs. |
| SS-149 | Eigene Radio-URLs MUST vor Aufnahme in die Senderliste tatsächlich Audio liefern; erfolglose Quellen erscheinen nicht als gespeicherte Sender. | U81; eigene Sender stehen vor Katalogsendern und bleiben lokal löschbar. Wiederholte Prüfung derselben kanonischen URL verwendet dieselbe ID; eine Änderung auf die URL eines anderen gespeicherten Senders wird abgelehnt. Ein Check gleichzeitig, höchstens 15 Sekunden bis zum ersten gültigen PCM-Buffer; abbrechbar, ohne lokale Audiowiedergabe und ohne laufende Musik zu unterbrechen. Kein Upload eigener URLs in ein öffentliches Verzeichnis. |
| SS-150 | Neue Chatnachrichten MUST akustisch und auf unterstützten Plattformen mit einer nativen Systembenachrichtigung meldbar sein. | U81/U83; neue fremde Nachrichten im eigenen aktiven Sprachchannel, auch bei sichtbarem Chat; keine Historie, eigenen Nachrichten oder zusätzlichen Join/Leave-Chatmeldungen. Headless bleibt ohne lokale Audioausgabe. |
| SS-151 | Automatisierte Builds, Paketprüfungen und Protokoll-/Oberflächentests MUST ohne anwesenden Nutzer ausführbar sein. | U81; kontrollierte Testidentitäten, lokale Testserver und simulierte Audioeingaben. Reale OS-Freigaben, Hardware-Audio und Store-Freigaben getrennt nachweisen. GitHub Actions ist der gewünschte Ausführungsort. |
| SS-152 | Direkt verteilte Desktop-Versionen SHOULD verifizierbare Updates anbieten. | U81/U115: automatische Prüfung, Installation und Neustart ausschließlich nach Nutzerklick. Feed, Signatur und Plattformwege nach O-20. Store-Versionen verwenden den jeweiligen Store-Weg. Laufende Gespräche und Hosts werden durch einen Updatefund nicht unterbrochen. |
| SS-153 | Die Einstellungen MUST einen kompakten About-Bereich mit App-Logo, Build-Version, Projekt-/Problemlinks und freiwilligen Support-Links enthalten. | U84; zufälliger kurzer Satz beim erneuten Öffnen ohne unmittelbare Wiederholung, während des Lesens unverändert. GitHub Sponsors, Buy Me a Coffee, Ko-fi und Liberapay verweisen auf YunaBraska. Kein automatischer Browseraufruf oder Zahlungsvorgang. Der Tab verändert keine Audio- oder Teilnahmezustände. |
| SS-154 | Headless MUST für neue Geräte eine Freigabe verlangen. | U86/U87. Eine Freigabe ist an den Raum und die Geräteidentität gebunden. Die lokale Konsole bleibt auch ohne Fernverwaltung verfügbar. Headless lehnt explizites Deaktivieren der Anfragen ab. Die Desktop-Einstellung bleibt erhalten. |
| SS-155 | Sichtbare Geräte-/Hostangaben MUST in Informationsansichten markierbar und kopierbar sein. | U88; Namen, DNS-/IP-Adressen mit Port und Geräte-ID als Klartext; Standard-Tastenkürzel und Text-Kontextmenü. Channel-Zeilen behalten ihre Aufklapp-/Beitrittsgesten. Member verwenden dieselbe Inspect-Ansicht ohne Zugangsaktionen. Ein Klick auf Namen oder Porträt öffnet sie direkt. Persönliche Lautstärke und verfügbare Übersetzungsoptionen stehen in dieser Ansicht, ohne separate Dialoge. Für sich selbst, System-Bots, offene Beitrittsanfragen und während Fernsteuerung werden diese persönlichen Audiooptionen nicht angeboten. |
| SS-156 | Die App SHOULD eine kompakte, optional aufgeklappte Hilfe zum Internetzugang anbieten. | U88; DNS/DDNS, gemeinsamen TCP-/UDP-Port, Firewall, Passwort sowie Grenzen durch CGNAT erklären. Externe Anleitungen nur nach Nutzerklick. Keine automatische Routerkonfiguration, Anbieteranmeldung oder Veröffentlichung. |
| SS-157 | Der Besitzer MUST ohne Supporter-Freischaltung im eigenen gehosteten Channel Bildschirm oder Fenster ausdrücklich freigeben können, mit Quellenauswahl, erforderlicher OS-Freigabe, Channel-Vorschau und separatem größenveränderbarem Betrachter. Die laufende Freigabe MUST unabhängig von seiner eigenen Channel-Teilnahme erhalten bleiben. Berechtigte Gäste MUST kostenlos zuschauen können, auch in Store-Versionen, und MUST NOT in diesem fremden Channel senden. | U90/U95/U97/U144; Der Stream gehört zum Host-Channel, nicht zum Sprachbeitritt des Besitzers. Channel-Wechsel oder Verbindungsverlust eines Teilnehmers beendet die Freigabe des Hosts nicht. Sichtbarkeit unterliegt dem bestehenden Channel-Zugang. Nach App-Neustart kein automatischer Capture-Start gemäß SS-163. U123: Pro App höchstens eine empfangene Bildquelle; Vorschau und separates Fenster dürfen diese Quelle gemeinsam nutzen. Senden und Empfangen schließen sich über alle eigenen Channels aus. U101: Bei Verlust der gewählten Quelle endet die Freigabe und erfordert einen ausdrücklichen Neustart; kein Quellenersatz. Plattform- und Lastnachweise nach O-22. |
| SS-158 | An eligible GitHub account MUST be usable on its devices without a device-count limit or license-key activation. | U141 supersedes the three-slot rules in U92/U97/U120. Desktop and headless retain the same account entitlement; neither mode consumes a provider activation. This does not change hosting or media resource limits. |
| SS-159 | Store-Versionen MUST ausschließlich den kostenlosen Funktionsumfang anbieten, ohne Kaufmenü und ohne Aktivierung extern erworbener Supporter-Lizenzen. GitHub- und Homebrew-Versionen MUST die Supporter-Freischaltung anbieten können. | U94/U95; Der Vertriebsweg steht beim Paketbau fest; importierte Einstellungen erzeugen keine Store-Freischaltung. |
| SS-160 | Sprache, Chat, Radio, Fernsteuerung, Bildschirm-Senden, drei eigene Channels, zehn Avatare und unbegrenzt viele gespeicherte beziehungsweise besuchte Channels MUST ohne Kauf nutzbar bleiben. | U95; keine Absenkung der Audioqualität für kostenlose Nutzer. Die Speicher-/Zugangsgrenzen des Protokolls bleiben unabhängig davon bestehen. U144: Zusätzliche Katalog-Avatare, Hosting ab dem vierten Channel und verlängerte Host-TTL gehören zu Supporter nach SS-004/SS-024/SS-098. Eigene Avatar-Uploads sind nach U121 bis nach dem ersten Release zurückgestellt. |
| SS-161 | Bildschirmfreigabe MUST optional Bildschirmton übertragen können. Empfangsseitig MUST der vorhandene lokale Musikregler einschließlich Stummschaltung diesen Ton steuern. Nach U123 MUST dieser Ton im zugehörigen Sprachchannel oder bei geöffnetem separatem Videofenster hörbar sein; eine Vorschau außerhalb dieses Sprachchannels MUST stumm bleiben. Bildschirmfreigabe und Radio MUST sich im selben Channel gegenseitig ausschließen, auch ohne Bildschirmton. Eine laufende Bildschirmfreigabe MUST die Radiowiedergabe dieses Channels unterbrechen; nach ihrem Ende MUST zuvor laufendes Radio fortgesetzt werden. Bildschirmstream und Radio in verschiedenen Channels MUST gleichzeitig möglich sein. | U96/U97/U103; Abschalten des Bildschirmtons beendet die Radio-Pause nicht. Bereits pausiertes Radio startet nach Ende der Freigabe nicht von selbst. Andere Channels bleiben von diesem Ausschluss unabhängig; gemeinsame Grenzen nach U104 gelten über alle Channels des Prozesses. Sprache bleibt unabhängig. Nur der Channel-Besitzer sendet Bild/Ton nach SS-157. |
| SS-162 | Offline Supporter access MUST end at the earlier of the confirmed paid expiry and seven days after the last successful eligibility check. | U141 supersedes offline access through the entire paid year under U98/U100. First-time eligibility requires an online check. Restart, transport failure, authentication failure or malformed data MUST NOT move the last successful check or paid expiry forward. Contributor exemptions use the same seven-day verification window. Confirmed ineligibility or expiry ends extras with data preserved under U105. |
| SS-163 | Nach vollständigem App-Neustart MUST eine Bildschirmfreigabe ausgeschaltet bleiben, bis sie ausdrücklich erneut gestartet wird. | U98; Aufnahmepfad startet ohne Quelle und inaktiv, automatisch geprüft. Laufender Host-Betrieb bei Teilnahmewechsel oder Reconnect bleibt gemäß SS-157 davon getrennt. |
| SS-164 | Die App MUST die übertragene Videoqualität bei Verbindungsengpässen automatisch pro betroffenem Empfänger reduzieren, bei stabiler Erholung wieder anheben und die tatsächlich empfangene Qualitätsstufe anzeigen. | U99 übernimmt das Empfängerprinzip aus SS-112; U108 setzt die Obergrenze auf 4K/UHD mit 30 Bildern pro Sekunde, mit automatischem Ab- und Aufstieg unabhängig vom Verbindungsweg. Ein langsamer Zuschauer darf allein keine Herabstufung anderer Zuschauer mit ausreichender Verbindung auslösen. Bitrate, Auflösung und Bildrate folgen den unter Technische Grenzen beschriebenen Stufen; O-22 hält verbleibende Nachweise fest. Die Anpassung betrifft die übertragenen Daten, einschließlich der Video-Vorschau. U107: Sprache hat Vorrang; bei verbleibender Überlastung Bild pausieren und nach Erholung automatisch fortsetzen. |
| SS-165 | Authenticated peers MUST preserve baseline operation when optional fields, capabilities or future message types are unknown. | U117. Wire revision 1 remains the baseline; optional capability intersections enable extensions. This also applies to unknown kinds inside authenticated encrypted chat envelopes. Unknown System-event kinds retain the validated message text as plain text without triggering an action or event sound; known event payloads remain strictly validated. Existing peers without a capability list retain the documented baseline. Invalid envelopes, malformed known commands and unapproved operations remain rejected. New features must use negotiated capabilities, not application-version guesses. |
| SS-166 | Portraits MUST display independent effective input/output mute badges without rewriting persistent user intent. | U118. Device loss, unavailable permissions and runtime audio failure contribute to presence. Recovery removes only the hardware restriction. Chat and channel portraits share one implementation. |
| SS-167 | After the first release, an optional local voice changer SHOULD offer simple controls for changing perceived pitch/resonance, including more masculine or feminine results, with a clear bypass to the original voice. | U126. This is accepted post-release direction, not a chosen model/algorithm or a claim of reliable identity/gender conversion. O-24 owns the implementation-readiness decision. |
| SS-168 | After the first release, optional local speech processing SHOULD improve clarity without masking wanted speech, with an audible original/processed comparison and a reversible per-input profile. | U126. Studio quality is an aspiration, not a guarantee for arbitrary microphones or clipped recordings. O-24 owns quality, latency, resource and device acceptance before implementation. |
| SS-169 | Joined SquadSpeak voice participants MUST be able to create and join optional games. Several games may run per channel, with one active game per identity. Leaving voice requires confirmation and forfeits a two-player game. | U129 and the corrected 2026-11-14 scope. The [channel games contract](channel-games.md) owns the ICQ-inspired elemental board game, invitations, shared Chat / Game view, one-game-per-user restriction, setup, readiness and ending rules. The earlier simple-duel interpretation is superseded. Existing voice/chat behavior and older peers remain covered by SS-165. |
| SS-170 | Direct-distribution Supporter eligibility MUST use the approved 12 USD one-time GitHub Sponsors tier for one year across participating apps, or an explicit contributor/maintainer entry in the owner-controlled CONTRIBUTORS.md. | U140/U141/U143. No product-specific repeat payment. Authenticate the actual GitHub account; match stable account and tier IDs rather than typed names or a file from a fork. A sum across all sponsorship tiers does not by itself prove payment for the selected tier. The selected tier is `ST_kwDOANHH_84ACiYG` (dashboard `665094`), recipient database ID `13748223`. The latest qualifying NEW_SPONSORSHIP timestamp plus one UTC calendar year sets expiry, not query time or the sum of prior terms. Duplicate activity IDs never add time. A matching REFUND at or after the latest payment disables the paid grant until a newer payment is visible. GitHub provides no refund-to-payment link, so an ambiguous later refund is handled conservatively. No automatic renewal. Store builds retain SS-159. |
| SS-171 | The app MUST check eligibility on GitHub sign-in and at app startup in the background, then daily while running. | U141. A due check resumes after sleep without duplicate requests. Existing valid cached access may be used within SS-162; the free app never waits for GitHub. Transient failures use bounded backoff and respect server retry guidance. An explicit refresh is available after sponsoring, only while signed in. Authentication survives an unavailable or incomplete eligibility response and app restart. A valid contributor entry is independent of sponsorship activity availability. Missing or incomplete activity never proves a paid grant. Sign-out clears the shared local credentials and cached access. Protect tokens and cached account/tier/expiry evidence using existing credential storage; an editable profile flag MUST NOT grant access. This is not a claim of tamper-proof enforcement against a modified client. |
| SS-172 | A private conversation MUST be scoped to one stable physical-host identity and two peer identities. | U164. Channel changes within that host preserve the conversation. The same peers on another host have a separate conversation. Names, avatars and IP addresses are not conversation identifiers. |
| SS-173 | The channel list MUST show private conversations with unexpired messages under their host's collapsible "Messages" folder and hide empty conversations and folders. | U164. A person inspection offers "Message" to open a composer. Opening it alone does not create a persistent conversation entry. The first accepted incoming or outgoing message creates the entry. Expiry does not discard an in-progress draft. |
| SS-174 | The host MUST own a private-message TTL setting independent of its channel settings, defaulting to 24 hours. | U164. Each accepted message retains its original UTC expiry across reads, retries, channel changes and restarts. Changes apply only to newly accepted messages. Existing UTC and bounded-history rules apply. |
| SS-175 | An available host MUST store accepted private messages for an offline recipient until their original expiry. | U164. Acknowledgement requires durable storage. An unavailable host does not produce a successful-send indication and the in-progress draft remains available. Expired unread messages are not delivered later. Admission follows SS-180. |
| SS-176 | SquadSpeak private-message content MUST be decryptable only at the conversation peers, not by the relay role or unrelated channel members. | U164/U165. Host routing and expiry metadata remain distinct from message content. Never reuse the shared channel key or silently fall back to host-readable content. A peer may expose its own conversation through authorized remote control under SS-178. Merely hosting the relay grants no access. No equivalent TeamSpeak confidentiality guarantee is implied. |
| SS-177 | Private-image senders MUST sanitize images before encryption and upload using the existing bounded decoding and PNG re-encoding behavior. | U165. Retain transparency, remove source metadata, and never upload the original after sanitation failure. Recipients validate decrypted images within the existing byte, pixel and format limits before display. A sender claim of sanitation is not proof. Reuse the existing decoder and platform isolation rules. The host stores and relays only the encrypted attachment. |
| SS-178 | Existing remote-control authorization MUST include reading and sending in the controlled user's private conversations without a separate permission. | U165. Reuse the target's conversation list and execute actions at the target under its identity. Private conversation keys remain at the target, with views and actions carried over the authenticated control connection. The controller has no independent conversation membership or microphone forwarding. Revocation or disconnect ends access and clears the remote view under existing remote-control rules. Host storage rights alone grant no remote-control rights. |
| SS-179 | Every supported ban or block MUST have an explicit reversal action for the authority that owns it, and the affected peer MUST be shown both imposition and removal. | U166. Show the affected channel, conversation or host scope. Deliver a persisted state change while connected, otherwise synchronize the current restriction state when the peer reconnects. Report removal only after durable success. Removing one restriction must not claim access if another restriction still applies. Unblocking does not bypass existing approval or password requirements. The notification path grants no access to restricted chat content. Channel reversal remains SS-093. Private blocking follows SS-180. No separate host-wide block is introduced. |
| SS-180 | Known peers from a shared approved channel MUST be able to start a private chat on that physical host without a second approval flow. Either peer MUST be able to block and unblock new messages in that conversation. | U167. Existing host access checks still apply. Offline delivery follows SS-175. Either active private block stops sending in both directions, persists across reconnect/restart and can be removed only by its owner. Block management remains reachable when the conversation has no unexpired messages. Existing messages retain their original TTL. Private blocking changes no channel membership. Channel kicks and bans remain channel-local under SS-093 and introduce no additional private block. No separate private kick or host-wide ban layer. Status and reversal follow SS-179. |
| SS-181 | Completing an accepted output-volume edit MUST play one short local cue at the selected category volume, unless playback is muted, unavailable or set to zero. | U169. No cue on profile loading or rejected edits. Dragging produces no queue of sounds. Feedback starts no microphone capture or audio-test state and uses the existing bounded sound player. |
| SS-182 | A host MUST be able to create, edit, close and delete a chat poll with single-choice or limited multiple-choice options. Participants MUST be able to change selections while it is open, and displayed results MUST contain only totals. | Planned, U170. Answer identities remain stable across renaming and addition. Deleting an answer deletes only its votes. Editing never resets unrelated votes. Aggregate presentation is not a promise of cryptographic anonymity from the host. Resolve O-29 before implementation. |
| SS-183 | Rejoining an already joined channel at the same endpoint MUST retain its connection and chat. A changed endpoint or terminated connection MUST remain reconnectable. | U171. The Join action is disabled for the active channel. Network callers are idempotent too. |
| SS-184 | Direct TS3 uses the shared channel, chat and audio UI with one active voice channel. Its identity and remembered passwords MUST use the existing encrypted credential storage. Profile settings MUST accept one local TS3 INI identity export of at most 16 KiB, preview its public UID and require confirmation before replacement. Invalid input, cancellation and failed persistence preserve the existing identity and connection. A confirmed successful import closes an active TS3 connection, preserves the imported key and security-level counter and survives restart. It changes neither the SquadSpeak identity nor nickname. Private key material stays outside QML, logs and remote-control commands. Server identity changes MUST fail verification. | U171. Initial support is Opus Voice/Music, channel/private text and nested channels. TS3 capture keeps its 64/128 kbit/s mono/stereo target while bounding each Opus frame to 484 bytes within the 500-byte datagram. The network worker paces frames at 20 ms, bounds queued speech to 120 ms, clears pending speech on mute/channel switch/reconnect, and sends an explicit end marker after a talk burst. Received end markers advance sequencing without generating packet-loss concealment. Remote control uses the same existing session and PTT gate. TS3 provides no SquadSpeak approval, persisted history, offline private delivery, image attachments, screen sharing, radio hosting or per-receiver quality negotiation. No false confidentiality or bitrate claims. |
| SS-185 | Address entry MUST reuse the authenticated protocol of an exactly matched pinned endpoint. For unknown endpoints, try SquadSpeak first, then Mumble and TS3 if no native endpoint responds. A supplied port applies to all probes. Without a port use 48763, 64738 and 9987 respectively. A pinned native endpoint or failed native identity verification MUST NOT switch protocols. | U172. A TS3 connection enters its default channel. Native access remains chat-only until Join. Passwords are requested on demand through the shared dialog. |
| SS-186 | Channel administration MUST remain with the respective host. The app MUST NOT add central conversation monitoring, automatic disclosure to the publisher or blanket word censorship. | U178. Reuse existing admission, channel bans and private blocks. These are scoped controls, not a global identity blacklist or an App Store approval guarantee. |
| SS-187 | Any future content-report action MUST identify its recipient and disclose only the participant-selected content after explicit confirmation. | U178. No automatic transcript, voice recording, full-history upload or host-readable private-chat fallback. Implementation and recipient handling require O-31 to be resolved. |
| SS-188 | The Mumble client MUST reuse the shared external-provider lifecycle, nested channel navigation, channel/private text, voice activation/PTT, mute/deafen and local playback controls. | U179. Use TLS 1.2 or newer for control and authenticated Mumble UDP for Opus. Negotiate legacy or Mumble 1.5 protobuf voice framing from the server version. Use the protocol's TLS voice tunnel while UDP is unavailable. The existing application certificate supplies a stable Mumble certificate identity. Pin the server public key before sending remembered credentials. On known servers, verify the saved pin during the TLS handshake before revealing the client certificate or proof of possession. Never use a changed key automatically. Server bandwidth bounds outgoing packets. Preserve 10/20/40/60 ms Opus frames without re-encoding, then feed the shared playback buffer. Channel ACL denial permits an access-token retry without claiming that every denial can be bypassed with a token. |
| SS-189 | Mumble MUST identify external members with its provider icon and recognized SquadSpeak members with their advertised avatar and no provider badge. | Metadata is untrusted display information, never permission. Send the login name only at authentication. Keep local mute and deafen independent of server restrictions and optional avatar updates. Only unregistered guests advertise an avatar in a session comment, within the server's text limit. Never edit a registered account's comment. Messages use the shared in-session history and private conversation list. Imported HTML becomes inert plain text without loading resources. Outgoing text escapes HTML metacharacters. Mumble has no server chat-history download or offline private delivery. Text-send success confirms transport acceptance, not recipient delivery. File transfer, images, whisper targets, positional audio, linked-channel voice, server administration and registered-account management are outside this client increment. Unsupported controls stay unavailable. |

Audio sources share interleaved stereo 48 kHz Opus with 20 ms frames and a
128 kbit/s total VBR target. Mono devices remain centred. Input gain, frequency
controls, receive normalization and the output limiter apply linked left/right
gain. Speech analysis uses a common gate with separate per-channel denoising
state. AEC3 processes both capture channels and bounds upper-band gain during
identified echo, without a fixed microphone low-pass. The local output-monitor
analysis reference may be mono. It is never transmitted.

Receivers negotiate `audio-stereo` for 128/64/32/20/12/8 kbit/s. The 128 and 64
kbit/s tiers preserve stereo, lower tiers use mono. Peers with only `audio-64`
start at 64, other peers start at 32. No peer receives an unknown bitrate label.
Healthy modern receivers receive source packets unchanged. Each needed lower
tier is encoded once per source and shared across its receivers. Two bad samples
lower one tier, ten good samples restore one tier. Video gives way when voice
falls below the negotiated best tier. A legacy host retains its quality labels
and can decode stereo Opus without a new wire revision. Bitrate labels describe
the receiver's target, not a guarantee about the source.

An output-monitor startup that fails or is interrupted before its first samples
is not repeated automatically for the same device. PTT and microphone capture
remain independent. Input settings show `App audio only` and a `Retry` action.
Only explicit retry, a different output device or a fresh app session opens
another attempt. Successful capture can stop and resume normally.

The `udp-audio` capability keeps signaling and admission on pinned TLS and binds
the DTLS fingerprint to that session. Opus RTP uses the host's existing service
port number over UDP, independently for each admitted connection. Blockage falls
back to bounded TLS audio; recovery restores UDP. Legacy peers retain baseline
voice/chat. Reliable audio is bounded to 128 KiB per connection so a simultaneous
first frame from 64 stereo sources fits while RTP source bindings are exchanged.
Reordering, replay rejection, source-slot reuse and Opus concealment
must be bounded. No external discovery or relay service is required.
In an active voice room, the media thread drains incoming RTP, handles
reordering, fans out microphone and radio frames and prepares each requested
bitrate once. Contiguous packets drain on the next event turn. A sequence
gap waits up to 20 ms from packet arrival before becoming due, or less if
the six-frame window fills. The next wake follows the earliest gap deadline.
The capture device and mixer use a separate audio thread.
An updated roster supplies the authorised sources and team boundaries.
Room changes invalidate queued capture. TeamSpeak and Mumble drain their
provider queues on the same media thread, pausing across roster changes
until the room accepts the new membership. Data reaching the engine still
passes the playback, participant and mute checks.

The service binds its listening port locally. Its existing media thread owns
live TLS sockets, DNS lookups, handshakes and certificate checks. The room
still checks the expected device, admission, permissions and team membership.
Only an admitted media connection can handle source bindings, acknowledgements
and reliable audio without the window thread. Pending room changes take
precedence over that path. Closing the connection cancels pending writes.
The wire format and saved public-key pins are unchanged.

Each connection reads partial TLS records even when one application frame
spans several records. A bounded handoff applies backpressure to the socket.
One write budget covers posted bytes and native buffers so that a screen
producer resumes when the queue drains. Pre-UDP peers still use the room
event loop for voice forwarding. While sharing a screen the control loop
arbitrates between music and screen audio.

UDP audio encryption and socket writes MUST run outside the Qt owner thread through
one shared sender. Ready connections take turns, preserving packet order within
each connection so one backlog cannot monopolize transmission. Its second worker
helps when either an in-flight send or eligible queued speech has waited 5 ms.
Repeated short sends cannot continually postpone that help. Each connection
still has at most one native write in flight. Per source and connection, the
sender queues up to six 20 ms packets for ordinary audio or up to 16 for a
reliable relay burst. Both share the 4096-packet limit and 120 ms deadline. Overload discards old audio, preserving RTP sequence gaps for receiver
loss feedback and adaptive quality, instead of adding stale audio to TLS.
Source removal cancels pending packets. Connection teardown cancels the queue
and finishes the one in-flight write before closing native transport resources.

The optional `udp-screen` capability carries the existing encoded frames through
an unordered, partially reliable WebRTC DataChannel (SCTP/DTLS/UDP). It shares
the authenticated endpoint, not audio's queue. This codec-independent path keeps
both H.264 and the portable MPEG-4 fallback. No native RTP video interoperability
is promised. Datagrams are limited to 16 KiB, SCTP send/receive buffers to 256 KiB,
and the application send backlog to 32 KiB plus one datagram. Packets expire after
100 ms. The receiver assembles one frame, bounded to 2 MiB plus 32 KiB metadata.
Lost frames expire at the next one-second maintenance pass after one second;
the following frame must be a keyframe. Decode acknowledgments use the same
UDP path, with TLS fallback. Legacy or UDP-blocked peers retain the existing
bounded TLS screen transport. Adaptation and voice priority remain per receiver.

### Ersetzte Anforderungen

Diese IDs bleiben zur Nachverfolgung erhalten und sind keine aktiven Vorgaben.

| ID | Ersetzung |
| --- | --- |
| SS-015 | Früherer Zugangsmodus "Jeder". Durch U16/U20 durch gespeicherte Host-Freigaben und die Anfragen-Option ersetzt. |
| SS-016 | Früherer Modus "Nur Kontakte". Durch U16 entfällt der OS-Kontakteabgleich. |
| SS-025 | Früherer Zugriff auf macOS-Kontakte. Durch U16 entfallen. |
| SS-030 | Früherer Channel-Beitritt ohne Anfrage. Durch U16 durch Freigabe neuer Clients ersetzt; Fern-PTT-Pairing bleibt gesondert. |

## Decision register

Closed entries retain their identifiers because requirements refer to them. A missing implementation is not a missing product decision.

| ID | Contract or remaining decision |
| --- | --- |
| O-01 | Closed: desktop and headless admission checks are specified by SS-044 through SS-050 and SS-154. Bans always win. |
| O-02 | Closed: auto-join/reconnect and manual-leave rules are SS-019/020/026/027/061/062. |
| O-03 | U124 defers enrolled target-speaker isolation until after the first release: local profile, deleted enrollment recording and optional model download remain its contract. Select and prove a suitable real-time model before offering it. All voices remain the default. Cross-device room coordination has no agreed data-sharing contract. U119 closes the echo default: enabled for new microphone profiles, individually switchable under SS-058. U133 extends the reference to the selected output device's digital mix when available. The app reference path has digital, device-state and fragmentation tests; hardware drift and real-room hearing evidence remain open. |
| O-04 | Closed: host acceptance time, persisted individual TTL, pagination and atomic replay rules apply; see SS-024/032/064 and technical limits below. |
| O-05 | Device profiles use OS device ID and direction. Explicit device loss pauses that direction; no silent switch from a chosen headset to speakers. Real-device reconnect evidence remains required. |
| O-06 | C++20/Qt; desktop first. Package baselines are macOS 14.4, Ubuntu 26.04 and Windows 10 version 1903 (U137). Windows 10 runtime certification, mobile deployment minimums and Bluetooth-only data transport remain open. Bluetooth audio is separate. |
| O-07 | Closed by U130: new microphone profiles enable separate Auto controls for gain and low cut; existing manual values remain manual. Moving either slider disables only its Auto flag, saved per actual input device. Input protection uses a sample-rate-independent peak envelope with immediate attenuation, 0.5 s recovery, a 0.89 peak ceiling and no upward amplification. Auto low cut starts at 20 Hz, detects sustained low-band dominance for 0.8 s and moves smoothly up to 100 Hz; a manual high cut bounds it further. It targets rumble, not speaker identity or every form of boomy timbre. Applied values and the frequency response remain visible. Processing adds no buffering or OS-gain changes. Raw clipping warnings remain: lost input samples are not claimed as restored. FFmpeg reconstruction is a separate reproducible offline evaluation, not an enabled live filter. |
| O-08 | Closed: hosting is independent of participation; multiple authorized chats but one personal voice channel. U109 gives all owned channels one service port. |
| O-09 | Closed for channel chat: Markdown, host-owned attachments and bounded lazy loading. Private attachments follow SS-177. Technical limits below apply to raster input. Originals never become a fallback after sanitation failure. |
| O-10 | Closed: explicit mute and temporary test absence gate the last requested transmit state. At the target, its own inputs and authorized controllers combine; newer releases supersede retained holds. Remote control has no local participant or microphone forwarding. |
| O-11 | Mobile functional parity remains required; native background hosting/capture, tray replacement and OS suspension need platform proof. No promise that an app can override OS suspension. |
| O-12 | Closed channel trust model: the host may decrypt channel chat and audio, retain history keys and authorize later readers. It is not end-to-end encryption against the host. Private conversations use the separate peer-only content boundary in SS-176 and delegated control in SS-178. |
| O-13 | Closed by U125: GPL-3.0-only for project code. Include its copyright notice and license in source and binary packages, with access to corresponding source. Preserve separate dependency/media notices. Dependency redistribution obligations still apply to binary packages. |
| O-14 | Closed: direct DNS/IPv4/IPv6 access and preapproval, with default TCP port 48763, re-resolution and pinned identity. U109 shares one port across owned channels; Supporter budgets are SS-004. |
| O-15 | Animated portraits: optional synchronized 2D motion with real speech activity and quiet idle states. Tone-responsive expressions remain unimplemented and must not claim reliable emotion recognition. Production contract: [avatars](avatars.md). |
| O-16 | Closed: only the impaired audio receiver is downgraded; healthy peers keep original packets. SS-112 and channel tests own the adaptation contract. |
| O-17 | Closed: additional scan uses TCP 48763-48783, only while Add is open; at most 16 parallel probes and 1500 ms per endpoint, loopback and directly connected private IPv4 subnets with at most 256 addresses each. |
| O-18 | Closed: one renamed System/Radio bot, chat-only appearance, local music attenuation and per-client automatic levels. |
| O-19 | Profile settings offer an opt-in desktop-notification switch, independently of app sounds and microphone/voice-output mute. The persisted preference defaults off. Native authorization or notification-service availability is queried at startup, on app activation and when settings open. Only explicitly enabling requests permission. Denial keeps the switch off and opens system settings; passive checks never prompt or open settings. Returning after a grant enables the saved intent, revocation makes the switch off, and disabling cancels a late authorization result. The saved opt-in can be cancelled in Profile settings while system authorization is absent or pending. A later OS grant cannot restore a cancelled opt-in. Native banners cover fresh foreign messages in subscribed chats, access/control requests and their accepted/rejected results, kick/ban events, and new SquadSpeak game invitations. Own messages, chat history and replayed invitations do not notify. Existing visible-chat behavior remains unchanged. Audible message cues remain restricted to the active voice channel under U148. Banners are silent and OS permissions, presentation choices and Focus remain authoritative. Native adapters cover Apple UserNotifications, Windows WinRT toasts, the Linux freedesktop notification service and Android notification channels. Windows portable installs register their Start-menu shortcut and per-user notification display name only on explicit opt-in. They preserve unrelated shortcuts and existing display names. If Windows cannot find the notification service after registration, banners stay off and the app reports unavailability instead of directing the user to permission settings. Linux exposes service availability because its protocol has no per-app permission query or standard permission-settings page. Android requests POST_NOTIFICATIONS on API 33 and newer and rechecks both app permission and channel state. Local mobile notifications need no push server when the running app receives an event. Delivery of new events after suspension or termination is not promised without a background transport or push provider. |
| O-20 | U115 closes installation timing: automatic checks, explicit user action to install/restart. Signed package/feed verification and platform installation remain required. A main merge builds and publishes a snapshot after verification. The manual release action and central weekly scheduler publish a regular release when product changes exist. Publication uses the exact checked artifacts, initially stages a draft, then makes it public. Developer signing and store credentials remain external gates. |
| O-21 | Implementation and deterministic HTTPS/headless acceptance are complete. The registered "Yuna Supporter" OAuth app uses public client ID `Ov23li8PQoxYilNhKyrn`, device flow, read:user and expiring tokens with automatic refresh. The 12 USD tier has dashboard ID `665094` and GraphQL ID `ST_kwDOANHH_84ACiYG`. The tier remains an unpublished draft. Real sponsor-side reads, device-code sign-in, maintainer recognition, refresh and installed-app restart persistence are verified. Eligibility reads the selected recipient's activity, without organization scope or unrelated sponsorships. Contributor recognition does not depend on activity availability. Synthetic tests cover repeated same-tier payments, refunds and account changes without requiring further purchases. Before live sales, publish the reviewed tier and complete the real paid-account and checkout checks. The activity API exposes no settlement identifier or refund-to-payment link. Do not claim exact settlement reconciliation. Review the actual checkout, withdrawal and cancellation paths for the annual benefit before selling it. Free desktop publication remains independent. |
| O-22 | Screen owner-only, 4K/30 upper tier, per-viewer adaptation, voice priority, resource-based admission under U173, one source/two radios. U112's measured comparison led to the optional UDP media paths documented above. U134 supersedes U131's strict app-only limitation: explicitly labelled computer audio may be selected when app-only capture is unavailable; never silently broaden an enabled app-only share. U135 permits whole-screen-only selection on Wayland for the first release; individual Wayland windows are post-release. Capture/audio/platform, sustained-load and listening evidence remain separate release requirements. |
| O-23 | Closed storage contract under U130: individually authenticated encrypted records in SQLite through QtSql/QSQLITE, bounded indexed pages and a 2 MiB database cache per open history. Transactional writes acknowledge only after commit; full or unwritable storage rejects new writes without evicting accepted unexpired messages. No aggregate history/message/image count or byte cap; per-item and transfer limits remain. Migrate the encrypted JSON store in one transaction, removing it only after commit. UTC milliseconds govern expiry. U127 limits new messages to 30 days when an extended preference lacks an active pass, preserving every stored expiry. The saved preference may resume after activation. The optional extended-retention capability gives current free readers full history; older clients receive a stable 30-day view of extended records and continue using baseline chat. |
| O-24 | Deliberately after the first release: voice changer and speech-clarity processing. Evaluate pitch plus formant/resonance control, compression, de-essing and conservative filtering before selecting a dependency/model. Agree the controls and measurable latency/resource/quality targets at that milestone. Do not infer permission to alter OS microphone gain or reuse a real person's voice profile. Automatic bass/input-gain work remains O-07 and is distinct from receiver loudness normalization. |
| O-25 | Closed by U128: all listeners in the affected active voice channel receive the appropriate join/leave/kick/ban cue; the removed client retains its kick/ban cue. Free-form System-bot announcements have a separate short cue. The same membership event must not also produce an ordinary chat or generic leave cue. History/replay produces no new-event cue; disabled event sounds, zero app-sound volume, missing output and headless remain silent. Voice input/output mute does not suppress app cues or bot speech. Roster updates carry an optional `departures` object keyed by removed member ID, with `kicked` or `banned` values. Missing or unknown values retain the normal leave cue; repeated snapshots do not replay it. The buffer is drained with each coalesced roster and cleared on host stop. `announcement.wav` supplies the separate 380 ms local cue. Apple banners are silent to avoid bypassing the local app-sound gain or playing twice. U148 optionally follows each cue with local system speech, including membership events on external providers and app lifecycle/access/control events. Speech uses the same display text and joins the selected output and app-only echo reference. It is never encoded into outbound voice packets. One bounded queue retains up to 64 notifications, keeping each cue and its speech together. Slider previews replace only queued previews. Normal quit disconnects first and waits for its final cue and speech, with a six-second shutdown deadline. Forced process termination cannot play an exit notification. Read at most 400 characters per message and retain at most 30 seconds of generated PCM. Native synthesis has a bounded deadline and reports failure instead of silently remaining active. U153 selects an explicit installed voice matching the app language. Only installed system voices may be used. Do not bundle voice models or download voices silently. Apple uses AVSpeechSynthesizer and Windows uses Windows.Media.SpeechSynthesis, producing PCM through the existing selected output and app-sound gain. Linux and Android synthesis remain unavailable until their installed engines can meet that PCM-routing contract. Platform availability and installed voices are separate requirements. |
| O-26 | The owner activated and clarified the first games increment on 2026-11-14 as the ICQ RPS board game with fire, water and ice. [Channel games](channel-games.md) owns the confirmed board rules and view/setup/lifecycle requirements. The simple-duel prototype is not acceptance evidence for that game. Other games remain proposals. |
| O-27 | U155 supersedes the U149 controls. The sender profile supplies a spoken-language hint. Channel preferences select the local translation target. Text identifies its source independently. Show the latest original transcript locally through a disclosure beside that participant, without creating host chat history. On failure or overload, resume original live audio and show a local status. These rules are accepted. Bound recognition, translation and synthesis queues. Unavailable local models and resource exhaustion retain original audio with a local status. Display visibility must not select which participant audio is processed. Apple's [TranslationSession](https://developer.apple.com/documentation/translation/translationsession) processes text locally and can identify a text source language. [SpeechTranscriber](https://developer.apple.com/documentation/speech/speechtranscriber) requires a locale. [AssetInventory](https://developer.apple.com/documentation/speech/assetinventory) manages shared local models and exposes a locale-reservation limit, not a guaranteed simultaneous-speaker capacity. Under U154 the shared experimental local pipeline uses SpeechAnalyzer and directly created TranslationSession instances on macOS, iOS and iPadOS 26. iOS uses a native preparation sheet instead of an AppKit panel. Apple translation execution requires physical mobile hardware, so simulator checks do not establish translated-output quality. Text translation availability is independent of on-device recognition. Voice replacement additionally requires Apple speech support. On SDKs and systems offering a strategy choice, use the low-latency local language models consistently for availability, preparation and translation. Normalize regional speech locales to supported translation locales. Preparation must report completion or an actionable native error, never silently leave a disabled control. Keep macOS 14.4 basic operation through availability checks and weak framework linkage. At most four recognition streams and four translation requests are active. Processing delays above ten seconds restore original audio. At most 160 translated chat results are cached locally. Code, image references and link addresses are excluded from text translation. Preparing models is explicit and cancellable. Resolve an installed synthesis voice in the selected target language with the existing quality ranking. Follow app-language changes for the default target and recheck installed voices on foreground entry and voice-inventory changes. Keep voice-inventory callbacks asynchronous to avoid re-entering Apple synthesis locks. Native model preparation, recognition, translation and synthesized PCM have been exercised on macOS. Mobile native execution must be verified separately. Apple model availability and transcription/translation quality remain experimental, not guaranteed for every language or device. |
| O-28 | Closed product decisions by U165/U166/U167: direct messaging for known peers, private block/unblock without kick, unchanged channel-local moderation, no new host-wide ban layer, sender image sanitation and private-chat access through existing remote-control authorization. Reuse one message presentation, Markdown/image processing, paging, receipts, TTL and persistence implementation. Own/foreign is an ownership distinction, not a separate chat type. Keep fixed two-peer routing and confidentiality as explicit private-conversation differences. Implementation reuses LocalChannel, ChatHistory, ChatContent and ChatPanel. Peer-only content uses signed CMS envelopes from the existing OpenSSL dependency and the authenticated peer certificate. Text, attachments, expiry, block state and remote control are covered through public TLS and native QML tests. No duplicate chat stack or new runtime dependency. |
| O-29 | Poll TODO, U170/SS-182. Before implementation resolve expiry and closing rules, who may vote, results timing, poll scope in private chats and remote control, and what happens to existing selections when the host tightens a multiple-choice limit. Reuse the structured chat compatibility contract SS-165, paging and host persistence. Older peers must keep ordinary chat working. No separate poll transport or persistence system is approved. |
| O-30 | Resolved interaction choices are in U173. Presence and roster updates now omit unchanged payloads per connection and resend current state after reconnect. Heartbeats and event messages retain their delivery rules. On-demand search filters the existing host/channel/private-chat list without changing voice participation or drafts. Media admission now pauses when multiple audio destinations miss their send deadlines or screen encoding repeatedly exceeds its frame budget. A five-second recovery hold applies across owned channels. One slow receiver alone does not block new participants. Large rosters use acknowledged 16 KiB chunks, atomic application and a bounded snapshot budget, shared with the existing remote-view sender. Audio playout has an independent byte budget. Remaining work: capture-quality/keyboard-transient diagnosis and sustained resource qualification. |
| O-31 | App Review content safety: U178 fixes the decentralized boundary and excludes central moderation and blanket word censorship. The [review draft](../app-review.md) distinguishes implemented controls from gaps. Resolve Apple's application of Guideline 1.2 to this client and any required reporting destination, handling and additional provider-specific safeguards before claiming Store readiness. Private-chat blocks are implemented for native SquadSpeak, not TS3. There is no in-app content-report workflow. Channel unban permits reconnection but does not actively notify a disconnected peer, leaving that SS-179 acceptance case open. No exemption for private or self-hosted chats has been established. This does not change direct-distribution release rules. |

## Translation scope

U114 (2026-10-04) confirms national official languages of European states, including non-EU and transcontinental countries, in addition to the 20 most-spoken distinct languages worldwide. U113 allows technically checked translations and correction reports without native-speaker certification. Keep one standard written locale per language; regional variants are not separate choices.

The release set has 55 language codes, including built-in English:

```
ar az be bg bn bs ca cnr cs da de el en es et fi fr ga ha hi hr hu hy
id is it ja ka kk lb lt lv mk mr mt nb nl pcm pl pt rm ro ru sk sl sq
sr sv sw te tr uk ur vi zh
```

English uses British conventions, Norwegian uses Bokmal, Portuguese uses Portugal, and Chinese uses simplified standard written Chinese. Regional/minority languages beyond this set remain later work. The global-language selection uses total first- and second-language speakers in the [2026 ranking](https://en.wikipedia.org/wiki/List_of_languages_by_total_number_of_speakers), treating Arabic as one UI language instead of separately counting Egyptian Arabic. All 55 choices are now offered. Source extraction and compiled-catalog tests enforce the complete set; remaining untranslated error paths are tracked in the release review.

## Sharing a native channel

IP display is off by default. A local profile can enable address controls
in general settings. This permits copying the host's listening endpoints and
explicitly revealing another participant's address. Invitation codes stay
available in either mode. Opening hosted room info on the desktop looks up
a missing public IPv4 via HTTPS at ipv4.ifconfig.me. The lookup is cancelled
when the pane closes, times out after three seconds and caches a successful
result in memory for five minutes. Local and public IPv6 addresses come from
the listening interfaces. A host can save one DNS name with an optional port
for all rooms. Address discovery does not verify inbound reachability.

The URL fragment uses one continuous `sq:` code and optionally a dot and a
room-specific token. The unpadded base64url payload begins with a tagged
address-family byte, 16 bytes of TLS device ID and an optional 8-byte child
room ID. Each endpoint has a type tag, optional non-default big-endian port,
and a fixed-size numeric address or length-prefixed ASCII name. There is one
record per address family and reachability class. A two-byte qChecksum covers
the payload for typing errors. Anyone receiving the link can decode it.

A loopback-only listener does not advertise its rooms on the LAN.
LAN announcements cannot replace an explicit DNS name or loopback address
when reconnecting or reopening a saved room.

For invitation links, prefer fresh discovery for the pinned host, then directly connected subnets,
public routes and finally other private routes. Only transport failures permit
trying another route. Abort on identity mismatch or denial. A valid meeting
token replaces the password until revoked. New devices still need approval.
A code cannot approve devices, pair them or trigger other protocol probes.

## Audio scheduling

One audio thread owns microphone capture, echo cancellation, noise reduction,
Opus coding, mixing and device playback. Bundled notification and game cues
are 24 kHz mono or stereo PCM16 WAVs. The same worker reads the embedded
data and mixes it into the voice output at the device rate. Cue gain stays
independent of voice gain. There is no separate sound-effect event loop.
The UI applies settings and device selection as queued snapshots. At most one
meter update awaits UI delivery. Continuous activity is sampled at 20 Hz.
The audio thread stops and joins before the model releases language resources.

The local host can monitor its own station directly from the decoder while
listening at home. Suppress that station's duplicate transport copy. Screen
sharing returns playback to the channel so active screen audio takes priority.

The existing channel transport owns authorization, routing and packet delivery.
Only six outgoing 20 ms frames can wait for transport. Discard frames older
than 120 ms and invalidate pending transmission on mute or a change of room,
device or transmission mode. The device clock keeps running through a blocked
UI. An interruption to network delivery can still exhaust buffered sound.

## Native channel transport

The established TLS connection carries frames with a four-byte network-order
length and at most 65,536 body bytes. Peers that negotiate `binary-chat`
send channel chat as 0x81, the 16-byte key epoch UUID and the authenticated
ciphertext. Key distribution, sender context, authorization and private chat
are unchanged. Released peers without that capability retain the JSON and
Base64 chat envelope. The [game protocol](channel-games.md#compatibility-and-traffic)
describes the compact game bodies within that envelope.

Keep the first 32 feature names in `capabilities` in stable order. Append
additional names in the optional `moreCapabilities` array of the same
handshake. Treat both as one offer. Only supported names participate in
negotiation. Older readers see the original array. A game requires its
specific rules revision even when both peers support the underlying chat.

Choose a transfer boundary that matches the operation. Chat history can be
read one page at a time. A furniture group is one validated edit. Movement
can supersede older positions. A room plan must be complete before display.
After checking access and stripping private fields, send ordinary plans in
one frame. With `office-plan-parts`, larger plans use up to three consecutive
frames. Each starts with 0x85, then the total byte length and byte offset
as unsigned 32-bit network-order integers. All parts except the last fill
the frame. The receiver checks the size, order and complete plan before
applying it. Disconnecting discards unfinished data. A peer unable to
receive the large plan can still use voice and chat.

After an interruption the client schedules its first retry in 1.5 to 2.25
seconds. Consecutive failures increase that range to 3 to 4.5 seconds and
then 6 to 9 seconds. Admission resets the delay. Manual joins bypass it.

### Room audiences

A whisper uses the current room transport and the recipient's established
private identity. The host routes sealed copies to the sender and intended
recipient. Team messages use individual copies for eligible teammates.
Text is limited to 4,096 UTF-8 bytes. Each sealed copy can occupy up to
12 KiB after Base64 encoding. The sender groups copies by the chat page
byte budget and reuses the request ID across groups for one local echo.
The host checks membership, blocks, live match and side. Scoped messages
stay out of public history and office bubbles. Each client holds up to
100 in memory for the connection. A missing target disables sending.
Changing targets restores that audience's own draft.

### Portable settings

Desktop profile files contain flat JSON with format SquadSpeak, version 1,
display preferences, appearance and room bookmarks. The file is unencrypted
and can reveal room addresses. Only export it to a trusted location.
An import validates the file before applying settings. Unknown fields
are ignored. Unknown versions are rejected. Existing bookmarks keep their
settings. New bookmarks have auto-join off. Credentials, device identity,
membership grants, host data and messages stay on the original device.

### Local network on Android

The local-only hotspot is started explicitly. Android asks for nearby
device access. The activity owns the reservation until it is stopped or
the activity ends. Other devices join the Wi-Fi network and use the normal
room invitation and admission checks. One participant hosts the game.

## Navigation and accessibility

Desktop navigation: the speaker strip has no idle Listening or Deafened caption. Existing state icons and accessible names carry those states. Keep owned hosts first, then connected hosts and finally a clearly separated Not connected section. Preserve alphabetical host ordering within each group and existing channel hierarchy. A missing client connection alone must not claim that an external server is offline. Desktop main windows restore their last normal size within the current display work area, including frame margins. Mobile window geometry remains managed by the OS.

Participant portraits scale continuously from the available cell width and height, retaining the existing size bounds. Changing between compact and stacked name placement must not jump portrait sizes. The active-speaker strip also grows continuously and stacks names beneath portraits only when they fit. Its visible remote-control header replaces a redundant connection-success notice. Failures remain visible. Tooltips do not repeat fully visible names, state badges or detail text. Icon-only actions, provider identification and truncated names retain brief delayed help. Common tooltips appear after one second of pointer hover and close after four seconds. Keyboard focus and screen readers retain accessible action names without opening a second copy of the label.

Keep the Social Networking category on macOS. Command-comma opens Settings.
Use the existing About and Quit actions. Remote control disables local Settings and About.
Persist text enlargement from 100% to 200% in steps of 25%. Apply system
text size on iPhone and iPad and reflow controls. Maintain 4.5:1 contrast for small text.
Reduce Motion governs automatic portrait playback and selection transitions.
System mode follows platform changes while running. Remove observers at shutdown.

## Office rooms

SquadSpeak opens the local office at startup without joining voice. Only
the authenticated owner on the local loopback connection can use this view.
Their avatar remains private until they join voice. Leaving voice returns
to the local room and preserves the chat draft and any pending match result.
The room menu offers Join while offline from voice and Leave while joined.

For other rooms, peers advertising `office` open the room with the channel
chat while joined in voice. The client remembers the full-text preference,
sidebar width and pin preference locally per host. The outfit belongs to
the client. Other text-only connections, external channels and clients
without the capability keep their existing chat interface. Each room is one native channel. The
channel directory owns the identity and name. The host stores furniture,
finishes and wall connections under the channel ID. Unconnected channels
start with a seeded garden. Joining through a door, the map or the channel
list uses the same admission, history, voice, games and radio. Voice guests
without office support appear in their channel and receive no office frames.
Private chats stay private.

The office and text view share the same room history and membership list.
The composer keeps a separate draft per room and audience. The room and
game open with the full width available. Tap the chat icon to open the
resizable left panel at 840 logical pixels or wider. Unpin it or use a
narrow window for a bottom drawer. Drag its handle to resize, pull down to dismiss or
use Escape. The adjacent Hosts icon swaps the contents in place and gives
access to room search and adding rooms. Settings and audio controls stay
in the footer. Select the room name there to switch rooms, inspect the
current room, manage members, control the radio when permitted or leave.
The shield opens access controls for managers and the member list for guests.
Room info, people, settings and radio use the same panel as chat and building.
Office tools stay above the drawer. The camera centres the player in the
remaining space. Full text unloads the scene. The unread dot opens the first
unread message. A bubble opens the matching message, requesting one page
if needed. The open chat hides duplicate bubbles. Reading through the
latest text clears unread status. A check on a placed item appears when
the room state confirms the edit.
Zoom uses the wheel, pinch or keyboard. Open the hammer and select a tile.
The chat panel shows its floor, wall and objects. Expand a row to edit it,
or select it again to fold the picker. Use the arrows to choose a wall
edge. An interior door connects tiles. Placing an exterior door adds a frame
immediately. It stays closed until a room manager selects it in build mode
and links a new room, another room on the host or a remote destination.
Disconnecting a door leaves the room and its history in place.
Under Objects, choose where to place the item and filter by category.
Edits apply immediately. Undo and redo stay at the top of the panel.
For a continuous brush, choose a floor or wall material before selecting
a tile. In a new one-tile room,
the floor brush starts selected. Tap the plus next to the floor to extend it
one tile at a time. While building, doors select the connection for editing.
Leave build mode to walk through a door. The view follows the passage
between the two thresholds. Selecting another person opens the chat member
dialog with the same permissions.
An identity determines two independent defaults. The initial voice portrait
comes from the free set. Each client derives the office outfit locally
until the person chooses a custom look. The portrait beside the name uses
the existing voice level, motion setting and sleep status. The host
marks a person idle after one hour without speech or movement. Walking and
speaking hide the sleep badge immediately.

With voice joined and the microphone open, the last person in a native
room sees their own speaking animation from local input energy. No speech
filtering or encoding runs for that indicator. The radio is not a listener.
Mute, released push-to-talk and leaving voice stop this input. Browsing
the home office without joining voice does not open the microphone.
Reduce motion controls portraits and scenery together. Select System, On or Off
in Settings. Tap a fountain to switch motion on or off locally. Walking stays
continuous. A speaking border remains visible when the portrait is still.
Use a wardrobe to open the shared chat and host panel. Edit your name and avatar, then choose clothing, primary and secondary colours, skin tone and accessories. The preview updates in the room. Closing the wardrobe restores the previous panel. Guests can edit their own profile without building rights.
The starter lobby has four indoor areas around a garden path. The arcade,
sleeping and dressing area, whiteboard corner and coffee lounge each have
two entrances. The radio sits on a record cabinet. The bedside lamp,
books and tea tray are tabletop items. Both the nightstand and the record
cabinet accept the same accessories as other tables.
The dividers, doors, floors and furniture are editable. A saved layout
takes precedence over the starter layout.
Builders can add a wardrobe from **Interactive furniture**.
Lying down
in a bed temporarily mutes the microphone and speaker. Getting up or leaving
the room removes only these temporary mutes. Previous settings and explicit
changes made while resting are preserved.
The speaker strip covers speakers whose labels are out of view or too small.

The optional hello field `catalog` contains the highest supported object,
floor, wall and theme IDs. Append new IDs without reassigning earlier ones.
The host checks edits against the common range, including removal and
replacement of a support with an unknown decoration. Without these bounds
a guest cannot be granted editing rights. Keep unknown IDs in valid snapshots
and render an unknown object with a question mark. This covers new catalogue
entries in the same tuple format. Changing the tuple structure needs a
separate compatibility decision.

The local renderer projects accessible neighbours through shared glass.
Exposed sections use the outdoor scene, host clock and available daylight
times. Each channel has its own radio and screen permissions.

Only the host can create, rename, delete, connect, move or detach rooms.
Furniture editors can change the room design. Grants end on disconnect.
Choose a free wall cell and a door, then create a room or dock a detached
room. A detached room keeps its own history, settings and connected rooms.
The return door uses the nearest free position to the opposite wall's centre.
The first spatial link positions the rooms. Further passages can connect
rooms that already have a position, including another entrance to the
same room. A shared door ID identifies both thresholds of each additional
passage. Moving or removing one leaves the others intact. The lock at
every local entrance opens the same destination room settings.
External destinations use the invitation or address flow with explicit
confirmation before publishing the endpoint.

In build mode select an existing door to preview changes. The door control
slides both thresholds. The room control moves the far wall along the opening.
Choose another wall to move the connection around a corner. Only confirmation
sends a single `shift` request. The host checks both wall offsets, room shapes,
windows and other doors before saving. One edge stores the parent ID, side
and offsets. If omitted, the return offset follows the centre on resize.
Unlinking preserves the room. Deleting a room requires separate confirmation.

Walking to a door or selecting a destination on the floor plan requests
admission to that channel. The source stays active until acceptance.
A visitor reaches the opposite threshold or a validated map destination.
Leaving a transit channel closes its temporary connection unless an
explicit chat, unconfirmed message or game still needs it.
The map uses the shared game viewport and the existing
room tree and roster. It supports local search by room or participant,
zoom and pan. The map replaces the live scene while open. Its speaking
indicator uses only audio already available in the current room.
A standard or Store host can build three rooms including the lobby. A
Supporter host can build 32, add eight shared pets and link external hosts.
The host's limit applies to everyone. Each room is 8 to 36 cells wide
and 6 to 28 deep, with at most 96 objects across all layers.

When Supporter expires, everyone keeps access to existing rooms, animals
and links. Above three rooms only removal is allowed. At three rooms
normal furnishing and internal links resume. Below three the host can
create another room. Adding or replacing animals and publishing external
links require Supporter.

The native directory keeps up to ten entries in `channels` and places
the remaining entries in `moreChannels`. The client validates both lists
as one directory. Each connection receives a filtered office plan on entry,
structural changes and changes to its access. Indices stay stable for movement
and pet updates. Hidden slots are empty. A locked adjacent door contains
only its public destination ID and name and the threshold on the current wall.
The host strips references to hidden parents and omits animal routes through
hidden rooms. A saved approval alone cannot unlock a password-protected plan.
The client can preview furniture from up to five accessible neighbours.
Drawings and external destination addresses stay in their own room.
An individual edit sends the room index and one object tuple (x, y, catalog
ID, paint, rotation, optional surface, finish and picture index). A floor object uses surface 0, a
back-wall object 1, a tabletop decoration 2 and a rug 3. A rug can sit
under furniture. Only an eligible supporting object can carry a tabletop
decoration. Removing the support clears the decoration and keeps the rug.

A move starts with 0x84 followed by room, x and y, one byte each. The high
bit of y requests a seat. The authenticated connection identifies the mover.
The host checks the room, destination and occupancy. It assigns nonzero
16-bit handles when publishing the roster. A 0x83 batch carries up to 128
rows of handle in network order, x and y with the seat bit. A handle only
resolves positions in that live roster. Leaving removes the mapping and
reconnecting rebuilds it. During backpressure the host refreshes the
channel from current positions when its connection can drain.
The office has a single movement format.
Selecting an office device sends a single ordinary move to a free neighboring
tile when needed. The client waits for the confirmed position and the visible
walk to finish before invoking the same controls as the chat. Choosing another
destination, leaving the view or replacing the device cancels the pending use.
No device action is sent for each step. Room permissions still apply.
Several people may use the same standing tile. If every neighbouring
tile contains furniture, the device tile itself is usable. Walking away
does not stop a playing radio.

A seat accepts one occupant at a time. Walking releases it. Editors cannot
remove an occupied seat. Layout edits use the
existing atomic host settings save. Presence, gestures and grants are
transient. Automatic reconnect and direct join use the requested channel.

Select a corner, use the area tool and select the opposite corner.
Tables and rugs with matching finishes join automatically. The save
control keeps the latest three groups of up to 16 objects locally,
including decorations and rugs. Select an origin and a saved group to
preview it. Confirmation sends one group edit. The host checks all layers
and permissions before committing the full change. A conflict rejects
the whole edit.

A coffee machine toggles coffee status. A meeting table picks a nearby
free seat. Focus rugs show headphones and suppress local speech bubbles
while the avatar is on the rug. They never mute a microphone or change
room access. Select an avatar to inspect the person. Select a display
during sharing to use the same resizable stream viewer as in the chat.

Voice stays in the channel unless a game temporarily routes team voice.
The host can hear audio it relays. Bubbles show public messages from the
current channel. They group rapid messages at the author or at a shared
anchor for text-only participants, show up to three lines for 4 to 12
seconds and use only cached previews. Seeing a bubble leaves the chat
unread. Each room figure uses the member's profile avatar for the head.
The portrait supplies the hair. Pick a jacket cut, colours and headwear
independently. The second of the five appearance values selects the cut.
Speaking and resting use the same activity data as the portrait. The
speaker strip covers speakers who are off screen, too small or have hidden
name tags.

Selecting the radio opens personal volume and, for people with radio
permission, the station list and transport controls in the same panel.
The local host can hear the playing station in the home office before
joining voice. Browsing other chats never subscribes to their audio.
Starting a game from home joins voice with a temporary microphone mute.
An explicit microphone change takes precedence. Leaving the call clears
the temporary mute without changing the saved microphone preference.

Selecting an idle TV opens the host's screen picker. Stopping a local
share is available in the office toolbar. A visible TV uses the existing
screen preview and viewer permissions. Room membership does not
grant screen access. Analog and digital clocks extrapolate host wall time using a monotonic
clock. The host refreshes that sample every 15 minutes and on clock jumps.
After each sample the next regular ping measures round-trip delay. Its
matching reply anchors the clock to the midpoint of the exchange. This
estimate assumes similar outbound and return delays. Frame timing and
asymmetric links can still produce small differences during a walk.

Invitations appear just above the composer while the lobby accepts players.
Selecting the card opens the same game as in text chat.

A room created from a doorway starts with one walkable tile against the
door. The host checks floor connectivity, valid entrances, occupied cells
and editing rights on every edit. A painted rectangle stays rectangular
when resized. A cut-out floor retains its empty space. The seven room finishes
also support a per-cell path of garden stones. In the build palette, choose
a wall edge and apply a material or surface finish. Choose a material first
to paint successive edges. Exterior edges and cut-outs accept individual
finishes. Door openings reject paint. Reset restores the room default.

The optional room field `walls` stores four characters per painted edge.
Each record holds the base-36 column and row, a side (north 0 through
west 3, clockwise) and one base-36 finish code. Its low three bits select
the material and the next two select the surface. Covering an edge with a
floor tile hides its finish until the edge is exposed again. Resizing drops
records outside the new bounds. Only the current room and authorised
neighbour previews receive the update.
There are five entrance styles. The host can choose a passage, wood, shoji,
glass or a sliding door. One style applies to both ends of each passage.
Additional doors carry a trailing style ID only for a non-default design.
External doors retain the access indicator. Tap a cell and choose a surface.
Single objects, paint, rotation and erasure take effect immediately.
Undo and redo keep the last 32 reversible cell edits locally in this room.
They send a normal edit with the expected previous tile, wall or object value.
The host rejects a mismatch. A group, door configuration or whiteboard
cannot be restored from a furniture tuple.
An area or group is a single explicit placement. Appearance, lighting
and placement previews are local.

Keep published furniture IDs stable. New catalogue limits extend the shared
prefix of object, floor, wall and theme IDs. Editors may only change objects
both sides know. A host editing its saved layout preserves unrecognized
room fields locally. Only explicitly supported fields enter the room view.
Use optional fields for decoration. Negotiate a capability before changing
an existing object's meaning, its permissions or its required wire shape.

Adjacent windows of the same style and frame colour form a single view.
Removing a pane splits the view. Windows, the outdoor scenery and previews
of connected rooms are drawn locally at the active room’s scale.
The overview includes these neighbours without attaching audio or video.
All three TV sizes follow the same screen sharing permissions.
Only the host can set a door to another SquadSpeak channel. The destination
may be a hosted channel or a saved SquadSpeak channel added through the usual
invitation flow. Before publishing an external door the owner confirms the
address and port shared with channel participants. An external door pins
the channel and device identity. A visitor confirms the external endpoint before
connecting. A changed endpoint requires fresh confirmation.

The destination checks each visitor’s password, approval and request limits
as for any join. The owner’s admission never grants access to other visitors.
A locked door shows the regular password form inside the office. The source
office, voice and text chat stay active until admission.
The visitor can withdraw a pending request. The sign pairs a symbol with
colour. Grey means unknown, yellow means waiting or password required,
red means refused, purple means unavailable and green means approved.
No background probes check access. A crossing identifies the source room
and doorway. The client remembers the last confirmed passage in memory.
A return uses the current position of that door. If it disappeared, the
room chooses a safe arrival point. Independently built external doors
use a unique reciprocal entrance on first arrival. If several match, the
room uses its normal spawn point. Walking back or using the return
shortcut resolves the exact entrance on the verified source. If that room is unreachable, visitors
can request the original host's lobby separately. Every return checks
admission again. Refusal does not grant lobby access.

The room shield and each local doorway open the same host-only access list.
A request identifies both the room and the guest, including in the shared
request queue. The list combines existing approvals, blocks, live editing
rights and pending requests on the host. A kick leaves approval intact.
Its marker clears on readmission, lost approval or host shutdown. No kick
history is written to disk. Offline approvals without a known name show a
short device ID. Editing rights are granted locally for the active visit to
the selected room, even while the owner is in a different voice room.

An ordinary doorway keeps the source view during the handoff and walks
inward from the confirmed threshold. The wall, trim and interior glazing
leave an opening at each door. Clicking a neighbouring floor walks through
its door and continues to the selected tile once entry succeeds. The room
map uses a direct doorway when available. Unconnected map destinations and
teleporters still use jumps. Nearby observers animate threshold crossings
from the existing room presence events without fetching another floor.
Room kits create individual editable items using ordinary furniture IDs.
New arrivals without a doorway spread across usable floor cells. In crowded
rooms, names appear for the local person, speakers and focused avatars.

The host and current builders can manage eight shared animals per office
using the paw button. All eight can be in one room. Each edit names one slot
and its previous species so concurrent changes in other slots survive.
The host saves only species IDs, with zero for an empty slot.

For each walk, the host uses the office seed, time, furniture and occupancy
to choose a route through free cells and internal doors. The host checks
the remaining path when furniture or room geometry changes. Obstructions
trigger a detour towards the same destination when reachable. Unrelated
edits leave a walk in progress. Clients advertising `office-pets` receive
active routes on entry, then only the changed slot. They sample the same
host start time, step interval and route even after a reconnect. Reduced
motion shows discrete steps. Animals never move a person or change voice
channels. No individual steps are streamed.

The channel ID, slot and species determine six stable traits. Affinity
and curiosity affect company and exploration. Activity changes pace,
the need for quiet changes rest and crowd tolerance, trust affects
response time and attachment encourages staying nearby. These traits
need no saved fields or network messages. The host checks once a second
and waits four to seven seconds before responding to a change in company.
A seated person may attract a cat to their lap. The cat stays on the seat
when they stand up. Depending on temperament, three to five people may
prompt a retreat to a quieter room or a distant resting place. A nap can
finish undisturbed.
The client derives lap position and jump height from the seat, its occupant
and the current walk. The host does not need to send extra animation data.

Anyone in the room can pet an animal or attract one with a bed, bowl or
ball. The host checks membership and limits repeats. The room sees who
petted the animal. This reaction is transient and never replayed on join.

Office sounds share the notification output and its volume. The change
preview uses the same path. Rain follows the local scene. Quiet
cues stop for speech, notifications, focus areas and hidden offices. Pet
movement itself is silent. When the room handles arrivals or departures,
its sound replaces the ordinary join and leave chimes. Door and teleport
sounds follow the game effects' speech fade, at 35% of their selected
gain. Explicitly enabled spoken announcements retain priority. There is no separate sound or position stream.

Desks have one seat. The name tag lasts for the occupancy.
The channel jukebox opens the host's radio controls and a
game table opens the arcade. A trophy can show the current game's winner.
All whiteboards in a room show one drawing. Each board counts as one
of 96 furniture items in the room. A furniture group holds up to 16 items.
Drawing uses a separate budget. Every joined participant can draw, undo
their most recent stroke or erase a stroke of their own. The host and room
admins can erase any stroke or clear the sheet.

While the pen moves, clients send batches of new points every 80 ms.
A temporary session handle associates previews with the pen. Previews
stay out of history. Visible wall boards redraw a local thumbnail at most
once per second while the sheet changes. No images cross the network.
Zoom and pan stay on the viewing device. The pen draws freehand. The line
tool commits just two endpoints. Rectangles and ellipses use closed pen
strokes. A text annotation contains two opposite corners
and one line of plain text limited to 24 UTF-16 code units. It is
erased, undone and expired as a single stroke.
Lifting the pen submits one complete stroke. The host derives authorship
from the connection and stores 2 to 256 samples per stroke. The first
sample encodes one of six colours. Each coordinate and each UTF-16
code unit costs one of the sheet's 1,800 units. The host rejects a
stroke as a whole when it would exceed the available space. Joining, erasing, undoing,
clearing or expiring strokes updates the visible sheet from the host.
The host encrypts strokes, authors and expiry times in the room history
database. Each stroke retains the message lifetime in effect when drawn.
Removing the last board hides the drawing. Adding another board to the
same room reveals any unexpired strokes.

Each teleporter has one fixed destination. Only the host can link one to
another owned room or change that link, including in furniture groups.
A link stores the stable room ID. Deleting the destination removes its
teleporters. Activating a pad uses the same approval, password and voice
handoff as a doorway. An unapproved room reveals no floor plan.

The host and current furniture editors can configure a telephone booth or
a teleporter to reach a TeamSpeak or Mumble server. The room stores a
display name and one invitation. The server icon follows the invitation.
Neighbour previews omit both connection objects.
The add-room form accepts the same codes. Manual address entry and address
display follow the profile's IP setting. The copy button copies the invitation
code. When enabled, the eye reveals its endpoint locally. The reversible `ts:` and `mu:` codes contain
a port, host and provider-bound checksum. Anyone with a code can recover
the endpoint. The checksum catches typing errors and grants no access.

Visitors join directly using their own local identity. The optional nickname
is local to the server. An entered password goes only to the connecting
client's provider adapter. The client checks that the booth still matches
before leaving room voice. A single dimmed local image replaces the live
office behind the existing server tree, chat and participant list.
The receiver button and connection failure both request an ordinary
join to the source room. Other clients animate departures and arrivals
from the existing presence updates.

Active offices on a host share one weather request to
[wttr.in](https://github.com/chubin/wttr.in) for the city represented by
the host's time zone. That city may be far away. An unknown city skips the
request. The latest valid reading survives a restart and expires for
display after six hours. Guests receive sunrise and sunset in minutes,
weather category and hemisphere. Clients render the sky and shadows locally.

Visible idle TVs rotate through the [NASA Image and Video Library](https://images.nasa.gov/).
Both services see the requesting device's public IP. Refresh after 30
minutes on success. A failure delays the next attempt for an hour.
A builder selects a shared picture index per frame using previous, next
or shuffle. A device requests only current-room pictures in view. It fetches
one thumbnail at a time and caches up to eight decoded and re-encoded
pictures in memory. Rooms cannot provide remote URLs. Without an image the client
uses a landscape generated from the index. Screen sharing takes priority.

## Technical limits

Active voice input and output use the existing playback clock to check
for stalled devices. Two seconds without PCM progress trigger a restart
of the affected stream. Silence counts as progress. Device errors retry
after 500 ms, doubling to at most 30 seconds until samples flow again.
Stopping transmission or playback cancels its pending recovery.

Automatic voice activation learns the ambient noise level. If a previously
loud environment would suppress speech that meets the default threshold,
two confident 10 ms speech detections in the same frame restore that
threshold. An explicit minimum still applies. Manual activation and
push-to-talk do not use this correction.

These are current implementation contracts with public tests, not claims of universal performance.

Die technischen Stufen sind 3840x2160/30 bei 12 Mbit/s, 1920x1080/30 bei
4 Mbit/s, 1280x720/15 bei 1,5 Mbit/s und 640x360/8 bei 350 kbit/s.
Das sind Obergrenzen/Zielbitraten, keine garantierten Empfangswerte; Seitenverhältnis
und kleinere Quellen bleiben erhalten. Eine reine Vorschau fordert höchstens die
kleinste Stufe an. Der große Betrachter beginnt höchstens bei 1080p und kann
nach stabiler Erholung auf UHD steigen. Drei schlechte Empfangs-/Decodierproben
senken eine Stufe; zehn stabile Sekunden erlauben einen Aufstieg. Nach Überlastung
der kleinsten Stufe pausiert Video und versucht nach drei Sekunden einen
Wiedereinstieg. Bestehende Audio-Engpasssignale und gemessene Encoder-Arbeit
lösen ebenfalls eine Reduktion aus. Ein einzelner langsamer Empfänger ändert
nicht die Stufe anderer Empfänger.

Je Zuschauer bleibt höchstens ein komprimiertes Bild mit maximal 2 MiB
unbestätigt. Der UDP-Pfad folgt den Grenzen oben; der TLS-Ersatzpfad schreibt
begrenzte 16-KiB-Blöcke und hält die Schreibwarteschlange klein. Codec-Instanzen werden pro benötigter Qualitätsstufe geteilt,
nicht je Zuschauer angelegt. Der Encoder nimmt höchstens sechs noch nicht
abgeholte Frames an und reduziert bei Überlauf den Bedarf. Es gibt keine
Aufzeichnung. Die Oberfläche zeigt die zuletzt empfangenen Abmessungen und
eine Lastpause. Qt verwendet denselben FFmpeg-Bestand wie der direkte Codec-Pfad;
unter macOS kommen passende Header aus dem gepinnten Quellenmanifest hinzu,
keine zweite Laufzeitbibliothek.

Prüfung beim Start und alle 15 Minuten; bei vorübergehenden Fehlern erfolgt
Rücknahme auf eine Minute bis eine Stunde Abstand. Die vorher bestätigte Laufzeit
bleibt bei Netzfehlern erhalten. Ablauf und bestätigte Ablehnung beenden die
Avatar-Freischaltung ohne Profiländerung. Der Ablauf wird auch bei einem wartenden
Netzaufruf oder belegter Speicherdatei gemeldet. Fehlgeschlagene lokale Änderungen
werden erneut gespeichert, solange die Datei weiterhin dem zuletzt gelesenen
Stand entspricht. Hat inzwischen eine andere Instanz beispielsweise einen neuen
Jahrespass gespeichert, wird deren neuer Stand übernommen. Eine erfolglose
Sperrspeicherung darf weder den unveränderten alten Nachweis wieder aktivieren
noch eine neuere Verlängerung überschreiben. Bei dauerhaft
nicht beschreibbarem Speicher bleibt die Sitzung ohne Extras. Ein Neustart kann
eine nie dauerhaft gespeicherte Sperre erst nach erneutem Anbieterkontakt erkennen.
Mehrere gleichzeitig laufende Profile übernehmen fremde Lizenzänderungen beim
nächsten Check, spätestens im regulären 15-Minuten-Intervall bei gesundem Speicher
und Netz. Kopiersicherheit gegenüber verändertem Programmcode oder Systemzeit
ist weiterhin keine zugesagte Eigenschaft.

Channel-Bilder nach U51: Dateien und kodierte Rasterdaten aus der Zwischenablage
bleiben beim Sender begrenzte, nicht dekodierte Quelldaten. Es gibt vor dem
Versand keine Dateivorschau. Liefert das OS ausschließlich ein bereits
gerendertes Zwischenablage-Bitmap, wird dieses für die Übertragung als PNG
kodiert. Ausschließlich der Host führt die Bereinigung im separaten
Decoder-Prozess aus. Rasterformate PNG, JPEG, WebP,
GIF und BMP sind anhand ihrer Signatur zugelassen; ein animiertes Quellbild wird
als erstes Einzelbild übertragen. Obergrenzen sind 25 MiB Quelle, 8192 Pixel
je Seite, 24 Megapixel und 8 MiB bereinigtes PNG. Neue Pixel enthalten keine
übernommenen Metadaten; Transparenz und angewandte Orientierung bleiben erhalten.
Der separate Prozess hat 20 Sekunden Laufzeit und eine Qt-Decodiergrenze von
128 MiB. Dies ist Prozessisolation mit Grenzen, keine OS-Sandbox oder Garantie
gegen unbekannte Decoderfehler. Empfänger prüfen Transfer-Prüfsumme,
PNG-Struktur, Größen und Host-Metadaten und rendern die unveränderte bereinigte
Kopie zur Anzeige. Sie führen keine zusätzliche Neukodierung aus. Ein
veränderter Sender umgeht die Host-Bereinigung nicht. Originaldaten sind
niemals der Fehler-Fallback.

Anhänge werden in bestätigten Blöcken von höchstens 16 KiB übertragen und beim
Host getrennt vom Text verschlüsselt gespeichert (TTL-gesteuerter Speicher,
32 MiB entschlüsselter Bildcache). Gemeinsam über alle eigenen Channels sind
höchstens vier Bild-Uploads gleichzeitig in Bearbeitung. Ein vollständiges Bild
wird erst nach Bereinigung und atomarer Speicherung als Nachricht bestätigt.
Ablauf entfernt zugehörige nicht mehr referenzierte Dateien; fehlende/defekte
Dateien werden als Fehler angezeigt.

Passwortzugang: Der Host speichert einen zufällig gesalzenen PBKDF2-HMAC-SHA256-
Prüfwert mit 600000 Iterationen. Client-Passwörter werden nur nach erfolgreichem
Beitritt und auf Wunsch gespeichert, getrennt pro bestätigter Host-Identität.
AES-256-GCM schützt diese Einträge; HKDF trennt den aus der OS-Geräteidentität
abgeleiteten Schlüssel vom Chat-Schlüssel. Vergessen entfernt den gespeicherten
Eintrag und erhält die aktuelle Verbindung. Das Passwort wird ausschließlich
über die geprüfte TLS-Verbindung übertragen, nicht über die Netzwerksuche.
Fehlversuche erhalten steigende, hostseitig gespeicherte Wartezeiten von
30 Sekunden bis 10 Minuten. Höchstens zwei Passwortberechnungen laufen parallel
außerhalb des Audio-/UI-Ereignisfadens. Kurzzeitige Auslastung löst einen zeitversetzten automatischen
Versuch aus; falsche Passwörter lösen keine automatische Wiederholung aus. Passwortänderungen während einer offenen Gerätefreigabe müssen vor
Zutritt erneut erfüllt werden; laufende Teilnehmer werden dabei nicht getrennt.

Address lookup before admission exposes public channel names, not the host user's
personal profile. After explicit controller approval, the authenticated control
response supplies the target user's display name. Older responses without that
optional name retain the public name until an authenticated profile is available.

Terminal TLS replies revoke admission immediately. After consuming a final
join/control/video decision, the receiver closes its connection. The sender
keeps draining transport input without executing further commands; the existing
maintenance timer removes non-closing legacy peers after five seconds. Such
peers remain counted against pending-admission limits and cannot refresh this
deadline, regain admission or keep image/relay work alive. Normal disconnection
and terminal replies share membership/key-rotation cleanup. This adds no wire
message or mandatory capability; pending approval/password negotiation stays open.

Roster snapshots share the remote-view sender's 2 MiB transfer budget and
16 KiB acknowledged chunks. Admission reserves 2 KiB per device plus 64 KiB
for shared metadata, so later profile edits cannot break existing connections.
Only a complete snapshot replaces the visible roster. Pending updates coalesce
without losing kick/ban reasons. Audio playout buffers at most 512 KiB per
transport, independently of source count. These are memory-safety bounds,
not a claim of unlimited host capacity.

Speech activation evaluates 20 ms frames, with 240 ms pre-roll in automatic mode, 40 ms for a manual threshold, and 300 ms hangover. PTT has no activation pre-roll. The longer automatic pre-roll prioritizes word beginnings over up to 180 ms additional onset delay compared with the previous 60 ms setting. Automatic admission and tail renewal require both sufficient level after the selected noise reduction and RNNoise speech likelihood of at least 0.6 in each 10 ms half of one frame. A second complete frame is not required, because it can discard word edges beyond the retained pre-roll. The accepted default prioritizes retaining speech even when this admits additional brief noise bursts. The local DeepFilter candidate also admits speech when its existing local SNR estimate is at least -10 dB in both halves, using the same single-frame confirmation. This leaves filtered PCM unchanged. The extended corpus checks clean, brief and noise-mixed speech through the capture pacer and decoder in mono and stereo. The longer pre-roll can admit additional brief noise. It does not promise removal of every keyboard or breathing sound. Strong breathing overlapping a word onset can also delay activation and remains outside this correction. Confirmed speech does not train the background-level estimate. Background learning and the admission comparison use the same processed signal level, so noise reduction does not create an extra hidden activation margin. The retained pre-roll includes the detection interval. Manual threshold range is -80 to 0 dBFS and stays level-based. Moving it disables its automation until explicitly re-enabled. Auto also offers a per-input optional minimum threshold, disabled by default with a retained initial value of -45 dBFS. The minimum is editable from -80 to 0 dBFS and bounds the learned threshold only in automatic voice activation. It does not alter PTT, manual activation or the audio waveform. It can reject quieter distant sounds but does not measure distance or identify a speaker. The live threshold remains visible in the existing meter and spectrum. Speaking portraits retain their highlight and speaking animation through pauses shorter than 240 ms, without delaying or extending audio transmission. Mute, disconnection and unavailability clear the visual hold immediately. One shared visible-window clock serves both static and animated portraits. Noise reduction defaults to 50% adaptive RNNoise processing when no strength was saved. Its slider still permits partial processing or Off. Within that strength, confident speech retains more of the aligned original signal to preserve consonants and timbre. Suppression returns smoothly toward the selected maximum during pauses. This adds no capture lookahead, enrollment or platform-specific filter. The processed meter and spectrum show this final blend before activation and encoding. While voice activation is closed, the area below the processed spectrum is lightly red and its hover explains that transmission is withheld. PTT and inactive capture do not show this gate shading. Rumble/gain automation and acoustic echo cancellation remain separate controls.

The device capture buffer retains up to 120 ms during short application callback stalls. This is reserve capacity, not a wait before processing. Microphone packets share one 20 ms capture pacer before SquadSpeak, TeamSpeak or Mumble transport. It holds at most eighteen encoded frames, covering 240 ms pre-roll plus a 120 ms callback. Late wakes release at most six frames. More than 100 ms of overdue queued audio is discarded, while newly captured frames remain eligible. An empty outgoing queue resets the cadence only after silence preceding the supplied capture batch, not merely because that batch arrived late. Excess capture retains the newest eighteen frames. Muting, capture reset, input/mode changes and channel changes clear queued capture. PTT sends its first frame immediately without pre-roll. The external voice worker also preserves sample-time cadence across its own delayed wakes, with a bounded nine-frame queue. A new utterance resets its deadline after silence. Duplicate end markers do not create additional packets, and normal talk-end waits until paced capture drains.

TeamSpeak receive packets are ordered by their wrapping sequence number before decoding. A missing packet can arrive up to 40 ms late. Each speaker retains at most six encoded packets, and queue pressure advances the oldest packet with bounded loss concealment. Duplicates never replay. Channel changes, disconnects, deafening and departed or muted peers discard pending packets. Empty talk-end packets consume their sequence number without generating audio.

Local playback starts with 100 ms of buffering for an unknown source and adapts within 40 to 160 ms when arrival gaps change. A first stall beyond the current delay can still interrupt playback before adaptation. Subsequent gaps within the learned budget must preserve every decoded frame. Playback starts when either the target depth is available or the startup deadline is reached, so an already buffered batch is not delayed twice. A late batch extends the pending playback deadline rather than starting another full prefill. When a speech pause drains the queue, reception refills the target depth before resuming, even if the pause is shorter than the new-utterance timeout. An arrival gap longer than 180 ms starts a new utterance once buffered playback has drained. Such pauses do not increase the learned jitter delay. A playback callback stalled for more than 180 ms also discards stale queued speech before restarting. After ten seconds of stable reception within an utterance, the next utterance uses 40 ms without dropping samples from ongoing speech. The decoded receive queue grows with the selected delay, retaining at most fourteen frames, including a six-frame reserve for simultaneous receive and output-callback stalls, with stale-frame expiry after the selected buffer delay plus 120 ms. Sources start independently, and removal and playback reset discard queued audio. Buffering changes timing only, not decoded samples, filters or normalization. The same path serves SquadSpeak, TeamSpeak and Mumble audio. Each device wakeup may refill up to two complete 20 ms blocks when the output buffer has room. A short write stops the current refill.

Receiver normalization follows the peak RMS of the last 400 ms of active audio per speaker, rather than boosting each quiet syllable. Silent frames do not train the gain. Sustained level changes still adapt, loud increases are reduced promptly, and the existing per-sample ramp avoids frame-boundary clicks. Manual volume and mute remain independent. This requires a fixed twenty-value history per active voice, with no added playback delay.

Deafening immediately stops the local voice and test-tone output streams and discards queued and incoming speech. App cues and bot speech remain independent under U148. Their temporary output closes after the announcement drains, or immediately when notifications are cancelled. Undeafening reopens voice output only while voice is active, without replaying old frames. The voice connection, microphone transmission and host media relay remain independent. Speaker-reference capture may remain active for echo cancellation while the microphone is in use.

The existing person Inspect volume row also exposes Auto. Its slider remains a local multiplier with Auto enabled, including zero for mute. Each explicit Auto choice is saved per person and output device, applies equally to SquadSpeak, TeamSpeak and Mumble voices, and survives reconnection. People without an explicit choice use the output device's general automatic-level setting. Automatic gain is bounded to eight times the received level. Extremely quiet or already damaged recordings are not guaranteed to match a healthy microphone.

External contact settings expire after 365 days without contact. This includes personal volume and Auto across output devices, channel music and language preferences, saved connections and passwords, device approvals, remote-control grants and blocks. A blocked device can therefore request access again after its record expires. Contacts visible through authenticated connections renew their timestamps, including people in other visible channels. Own identity, input/output profiles, owned channels and host settings do not expire. Messages retain their separate host-selected lifetimes. Expired private contacts also release their conversation metadata and expired history files. Existing settings files gain optional UTC epoch-millisecond timestamps without a new schema version or a separate migration script. Missing timestamps receive one full retention period on first load. Missing settings use their established defaults, and unrelated unknown fields survive saves. Contact changes are collected without immediate writes. Maintenance runs after identity loading, once a minute during operation and on clean shutdown, outside the audio callbacks. Only explicitly saved preferences get timestamp entries.

A stalled UDP handshake is renegotiated after five seconds. Consecutive failed attempts back off to ten, twenty and at most thirty seconds. Confirmed UDP delivery resets that backoff. The authenticated signaling connection and existing reliable-audio behavior remain available during recovery.

Release version resolution is shared by CMake and CI: UTC YYYY.M.D with no leading zeroes, for example 2026.10.4. This is calendar versioning with SemVer-compatible numeric syntax, not a promise that the year represents API compatibility. All jobs in a release use the same resolved value. Existing release tags are not overwritten; another release on the same UTC day currently fails rather than replacing reviewed packages.

## Acceptance scenarios

For delivery evidence see the [roadmap](../roadmap.md). Follow the
[device handoff](../development.md#device-checks-with-limited-human-time)
for physical checks and reuse of earlier observations (U138). A planned
scenario does not establish that the feature shipped or passed.

| Nachweis | Anforderungen | Szenario an der App-Grenze | Geplanter Nachweis / Lücke |
| --- | --- | --- | --- |
| A-01 | SS-001, SS-003, SS-004, SS-031, SS-060 | Nutzer öffnet die kostenlose App über Menüleiste beziehungsweise Tray, nutzt den eigenen Standardchannel und tritt dann einem fremden Sprachchannel bei. Ein vierter eigener Channel und zwei gleichzeitig aktive Sprachchannels werden versucht. | Kostenlos lassen sich bis zu drei eigene Channels anlegen. Nur ein Sprachchannel ist aktiv. Die eigenen Channels bleiben erreichbar. Supporter-Mehrchannels gesondert nach A-63 prüfen. Verfügbaren und fehlenden Tray nach O-06/O-07 prüfen. |
| A-02 | SS-002, SS-044, SS-045, SS-063 | Zwei bisher unbekannte Geräte finden ohne Internet einen Host mit der standardmäßig eingeschalteten Anfragen-Option und senden eine zulässige Anfrage. Ein Netzwerkadapter kommt während des Betriebs hinzu und wird später ersetzt. Danach schaltet der Host neue Anfragen aus. | Lokale Erkennung und Anfrage funktionieren über die unterstützten Wege; Netzwerkwechsel erfordern keinen App-Neustart. `tests/discovery-network.sh` prüft Discovery und TLS-Chat nach zwei Linux-Netzwechseln. Unbekannte Clients erhalten ohne Bestätigung keinen Channel-Zugang; bei ausgeschalteter Option sind neue Anfragen/Beitritte gesperrt. O-01/O-06. |
| A-03 | SS-006, SS-007, SS-008, SS-068 | Nutzer beginnt mit Systemgeräten, wählt andere Geräte, verändert Systemstandard und entfernt ein gewähltes Gerät. | Kontrollierte Aufnahme/Wiedergabe und sichtbarer Gerätezustand; bei Gerätewechsel das zugehörige Profil aktivieren. Kein Profil allein anhand eines gleichen Gerätenamens zuordnen. Wiedererkennung und Fehlerverhalten nach O-05, gezielte Profilprüfung nach A-25. |
| A-04 | SS-009, SS-010, SS-013, SS-056 | Nutzer verändert Personenlautstärke, Mikrofonfilter und optionale Rauschunterdrückung bei definierten Testsignalen und Sprachbeispielen. | Lokale Wiedergabelautstärke, gesendete Mikrofonverarbeitung und Spektrumanzeige getrennt prüfen; tatsächlich veränderte Frequenzanteile müssen zur Einstellung passen. O-07. |
| A-05 | SS-011, SS-012, SS-058 | Zwei Personen mit getrennten Mikrofonen/Lautsprechern im selben Raum sprechen abwechselnd und gleichzeitig; ein dritter Teilnehmer hört außerhalb des Raums. Fremder App-Ton läuft, Echounterdrückung wird ein-/ausgeschaltet. | Vorab automatisiert den Mix unabhängiger Programme am gewählten Gerät, fehlende Geräte, Stop/Neustart und Referenzwechsel prüfen. Im Raum unterschiedliche Pegel/Abstände und Geräte vergleichen; Echo, Doppelerfassung, Sprachverlust und Wirkung der Optionen durch Messung und Hörvergleich auswerten. Die Spektrumanzeige allein ist kein Wirkungsnachweis. O-03/O-06. |
| A-06 | SS-014 | Nutzer nimmt freiwillig eine Stimmprobe auf, überspringt sie oder bricht sie ab; Profil wird gegebenenfalls entfernt. | Nutzbarer Basisbetrieb ohne Probe vorgeschlagen; Rohdaten-/Profil-Lebensdauer und messbaren Nutzen getrennt prüfen. O-03. |
| A-07 | SS-005, SS-017, SS-043, SS-044, SS-045, SS-046, SS-047, SS-063 | Unbekannter Client fragt an; Host bestätigt oder lehnt ab, startet neu und erhält den wiederkehrenden Client. Anfragen an/aus und optionales Passwort an/aus werden kombiniert. | Entscheidungen bleiben demselben Client zugeordnet; Bestätigte benötigen keine Beitrittsanfrage oder erneute manuelle Freigabe; Vorabfreigabe zusätzlich in A-24 prüfen. Unbekannte kommen bei ausgeschalteten Anfragen nicht hinein; optionales Passwort bleibt eine zusätzliche Bedingung. Kein OS-Kontaktezugriff. Erneute Anfrage nach Wartezeit, Freigabeentzug und getrennte gespeicherte Sperre nach O-01 prüfen; Headless-Ausnahme nach A-58. |
| A-08 | SS-018, SS-019, SS-026, SS-027, SS-061, SS-062 | Client speichert Zugang, aktiviert Auto-Beitritt für mehrere Channels, startet in verschiedenen Sendezuständen neu, verlässt manuell einen Channel und trifft auf geänderte Zugangsdaten oder gleichnamige fremde Hosts. | Letzten passenden Channel bevorzugen; manuelles Verlassen stoppt Auto-Beitritt zu diesem Channel. Letzten maßgeblichen Sendezustand einschließlich PTT-Freigabe wiederherstellen. Zugang und Stummschaltung getrennt von Host-Identität prüfen. O-01/O-02/O-10. |
| A-09 | SS-020, SS-021, SS-027 | Verbindung reißt bei inaktivem/aktivem Senden ab; Host kehrt zurück oder bleibt weg. Während der Unterbrechung wird gegebenenfalls eine neue Eingabe erfasst. | Reconnect zum selben Host ohne Übernahme durch ein anderes Gerät; letzten maßgeblichen Zustand wiederherstellen, bekannte spätere Änderungen berücksichtigen und keine alten Audiodaten abspielen. O-02/O-10. |
| A-10 | SS-022, SS-023, SS-024, SS-032, SS-064 | Nachrichten unterschiedlichen Alters werden gesendet; neue Clients werden bestätigt, Host/Client schlafen oder starten neu; kontrollierte Uhr erreicht den Ablaufzeitpunkt. | Jede Nachricht verfällt einzeln. Noch gültige Historie einschließlich Bildanhängen ist für neue bestätigte Clients entschlüsselbar, auch ohne weitere anwesende Teilnehmer. Neustart, Reconnect und erneute Schlüsselbereitstellung verlängern die TTL nicht. Abgelaufene Client-Kopien beleben den Verlauf nicht wieder. O-04/O-09/O-12. |
| A-11 | SS-011, SS-012 | Teilnehmerzahl und Netzwerkstörung steigen auf den vereinbarten Testgeräten. | Last- und Dauertest mit Messung der vereinbarten Grenzen und Verhalten bei Überlast; keine frei erfundene Maximalzahl. O-06. |
| A-12 | SS-006, SS-011, SS-014 | Mikrofonzugriff ist verweigert oder wird entzogen; Nutzer ist stumm; die Automatik läuft oder eine Stimmprobe wird begonnen. | Verständliche Zustände und definiertes Aufnahme-/Übertragungsverhalten prüfen. Berechtigungs- und Stummvertrag vor Umsetzung klären. O-02/O-03/O-05. |
| A-13 | SS-028, SS-029, SS-033 | Teilnehmer senden formatierte Nachrichten, Tabellen, explizite Links, rohe URLs mit Satzzeichen/Query/Fragment sowie dieselben URLs in Inline-Code und Codeblöcken. | Formatierung, Tabellenspalten und Ziele auf mehreren Clients vergleichen; kein doppeltes Verlinken, kein Textverlust und keine automatischen URL-Klicks. Code verwendet feste Zeichenbreite und einen eigenen Hintergrund; Zitate sind von normalem Text unterscheidbar, jeweils in Hell/Dunkel und schmalen Fenstern. Kopieren erhält Zeilenumbrüche und Einrückungen. Syntax-Randfälle, Code-Ausnahmen und Schemes nach O-09 prüfen. |
| A-14 | SS-024, SS-028, SS-029 | Unvollständiges Markdown, HTML-Text, Bildsyntax und unbekannte Linkschemata werden empfangen; eine Nachricht mit Links verfällt. | Nach festgelegtem Umfang lesbar darstellen, keine HTML-Ausführung/ungeplanten externen Abrufe, abgelaufene Nachricht aus App-Verlauf entfernen. Bereits geöffnete Browserseiten oder vom Nutzer kopierte Inhalte sind nicht durch die Chat-TTL löschbar. O-04/O-09. |
| A-15 | SS-024, SS-034, SS-051, SS-052 | Clients teilen Channel-Bilder mit Metadaten, Orientierung und Alpha; außerdem beschädigte, übergroße oder manipulierte Dateien. Bereinigung/Übertragung bricht ab; Nachricht verfällt. | Nach U51 erzeugt ausschließlich der Host vor der Weitergabe eine Pixeldatei ohne übernommene Metadaten; Transparenz bleibt erhalten. Bei Fehlern keine Originaldatei an Empfänger weitergeben. Empfangsprüfung, Ressourcenlimits, Offline-Verhalten und Bild-TTL nach O-04/O-09 prüfen; ein veränderter Sender darf Bereinigung nicht als Vertrauensbeweis behaupten. |
| A-16 | SS-027, SS-035 | Nutzer hält/löst PTT, wechselt Fokus/Belegung, startet bei aktivem oder inaktivem Sendezustand neu; Eingabeberechtigung fehlt oder wird entzogen. | Empfänger prüft tatsächlich übertragenen Ton. Gespeicherte Freigabe wird nach U18 wiederhergestellt, bekannte spätere Freigabeänderungen werden berücksichtigt. Berechtigungsfehler und Wiederherstellung nach O-10 getrennt behandeln. |
| A-17 | SS-012, SS-036, SS-055, SS-059, SS-085 | Im Sound-to-Talk-Modus folgen Sprache, Pausen, Spielton, Tastatur und empfangene Stimmen; Nutzer verändert die sichtbare Schwelle und nutzt automatische Anpassung. | Live-Pegel, Schwellwert und tatsächlichen Sendestatus vergleichen. Wortanfänge/-enden, Fehlaktivierungen und Übergang zwischen manuellem Eingriff und Automatik nach O-07/O-10 prüfen. |
| A-18 | SS-027, SS-035, SS-037, SS-038, SS-039, SS-084, SS-086 | Gekoppelter Controller A ohne Channel-Beitritt steuert Mikrofon B in einem auf C gehosteten Channel. Lokale und entfernte Eingaben überlappen; Steuersignale werden verspätet oder doppelt zugestellt. | Nur B sendet durch diese Belegung in seinen aktiven Channel. Je Eingabequelle ersetzt ein bekannter neuerer Zustand den älteren. Lokale und entfernte Freigaben wirken nach U35 gemeinsam; ausdrücklich stumm und temporäre Sperren haben Vorrang. Weitere Wiederherstellungsregeln nach O-10. |
| A-19 | SS-027, SS-040, SS-041 | Fern-PTT wird vor/nach der Freigabe am Ziel ausgelöst. Bei aktivem/inaktivem Senden verliert der Controller die Verbindung; Ziel schläft oder startet neu; Controller erfasst währenddessen Loslassen oder bleibt ohne neuere Eingabe. | Ohne Zielfreigabe keine Fernsteuerung. Automatischer Reconnect ohne erneute Freigabe; letzten maßgeblichen Sendezustand nach U18 wiederherstellen, keine pauschale Rücksetzung auf inaktiv. Bekannte spätere Freigabeänderungen ersetzen ältere. Channel-Freigaben ersetzen keine Fernsteuerungsrechte. U63/O-10. |
| A-20 | SS-003, SS-004, SS-042, SS-159 | Gemischte Gruppen der fünf Zielsysteme tauschen Host-, Teilnehmer-, Fern-PTT-Steuer- und Mikrofonrollen. Mobile Hosts werden bei App-Wechsel, automatischer und manueller Sperre sowie ohne eigene Sprachaktivität geprüft. | Gleiche Grundfunktionen nach U12; keine verdeckte Beschränkung auf mobile Clients. Die bestätigte Store-Ausnahme nach U95 betrifft nur Supporter-Funktionen, nicht kostenlose Teilnahme und Bildschirm-Senden/-Empfang nach U144. Betriebssystembedingte Lösungen nach U19/O-11 gesondert prüfen. Ein gegebenenfalls gewähltes Wachhalten nur für seinen tatsächlichen Wirkungsbereich abnehmen. |
| A-21 | SS-047, SS-048, SS-049, SS-050 | Derselbe Client fragt wiederholt, parallel, vor/bei Ablauf der Wartezeit und nach Reconnect/Neustart an. Zusätzlich wechseln Gerätenamen, Verbindungsadressen und behauptete Identitäten. | Host setzt steigende Wartezeiten durch; Client zeigt verbleibende Zeit verständlich. Verfrühte Anfragen werden ohne neue Host-Dialoge unmittelbar abgelehnt. Identitätswechsel, Gesamtlast, persistente Zähler und Rücksetzung gemäß O-01 prüfen; keine unbelegte Garantie vollständiger Spam-Unmöglichkeit. |
| A-22 | SS-053, SS-054, SS-064 | Mindestens drei berechtigte Clients tauschen Chat/Bilder aus. Host-Besitzer ist in einem anderen Channel; Host startet neu und bestätigt später einen neuen Client nach Anfrage oder per Vorabfreigabe, während sonst kein Teilnehmer anwesend ist. Unberechtigte Clients versuchen Zugriff; verschlüsselte Daten werden verändert oder wiederholt. | Alle berechtigten Empfänger einschließlich neuer Clients entschlüsseln zulässige Inhalte. Host verwaltet Schlüssel als erlaubter Endpunkt; kein Internetdienst erforderlich. Unberechtigte erhalten keine Schlüssel/Inhalte. Persistenz, Integrität, Replay, Schlüsselwechsel und verlorener Zustand nach O-12 prüfen; niemals still auf Klartext zurückfallen. |
| A-23 | SS-010, SS-055, SS-056, SS-057, SS-058, SS-059, SS-085 | Definierte Töne, Sprache, überlappende Stimmen und Rauschen werden eingespeist; Nutzer betrachtet Pegel/Spektrum/Hinweise und verändert Filter, Echooption und Aktivierungsschwelle. | Anzeigen reagieren nachvollziehbar; Vorschläge sind als Schätzung erkennbar. Filterwirkung und tatsächlichen Sendebeginn über Aufnahme/Empfang messen; keine Behauptung sicherer Stimmtrennung aufgrund einer Spektrummarkierung. Reale Raumtests bleiben A-05. |
| A-24 | SS-005, SS-047, SS-063, SS-064, SS-065 | Host A gibt Gerät B, das selbst einen Channel hostet, ohne Anfrage für A frei. B tritt mit/ohne zusätzliche Passwortbedingung bei; A wird neu gestartet. Anfragen sind dabei an beziehungsweise aus. Ein anderes Gerät mit gleichem Namen und ein Teilnehmer aus Bs Channel versuchen ebenfalls den Beitritt. | Vorabfreigabe bleibt der ausgewählten Geräteidentität zugeordnet. B benötigt keine Anfrage oder erneute manuelle Bestätigung und erhält dieselbe gültige Historie wie nach bestätigter Anfrage. Weitere Zugangsbedingungen bleiben wirksam. Keine automatische Freigabe anderer Geräte oder Fern-PTT-Kopplung. Auswahl und Identitätsbindung nach O-01/O-12 prüfen. |
| A-25 | SS-009, SS-027, SS-066, SS-067, SS-068, SS-069 | Nutzer stellt zwei Mikrofone und zwei Ausgaben einschließlich AirPods unterschiedlich ein. Er wechselt Geräte ausdrücklich und über Systemstandard, kehrt zurück, startet die App neu, wechselt den Channel und verwendet erstmals ein weiteres Gerät. Zusätzlich wechselt er nur eine Richtung und das Mikrofon während PTT. | Eingangsfilter, Stimmeinstellungen, Sprachaktivierungskonfiguration und Ausgangspegel einschließlich Personenlautstärken werden am jeweils zugehörigen Gerät wiederhergestellt. Nur die tatsächlich gewechselte Richtung lädt ein anderes Profil; Channel-Wechsel überschreibt die Profile nicht. Unbekanntes Gerät erhält eigene justierbare Einstellungen. Fehlende/gleichnamige Geräte und Betriebsarten gemäß O-05 prüfen; die geräteunabhängige Sprechtaste und ihre gehaltene Freigabe bleiben gemäß SS-087 erhalten. |
| A-26 | SS-070 | Ein Außenstehender erhält den veröffentlichten Quellstand einer App-Version und prüft Lizenz, enthaltenen projektspezifischen Code sowie die für den Bau angegebenen Abhängigkeiten. | Projektcode und Plattformanbindungen stehen unter GPL-3.0-only. Binärpakete enthalten den unveränderten Lizenztext mit Projekthinweis; Releases verweisen auf ihren genauen Quellstand samt Bauanweisungen. Drittanbieter- und Medienhinweise bleiben erhalten. Ein Paket ohne Lizenz oder zugänglichen passenden Quellstand besteht die Abnahme nicht. |
| A-27 | SS-071 | Ein Nutzer ohne Audiowissen öffnet die grundlegenden Audioeinstellungen, passt seine hörbare Lautstärke an und findet vorhandene Unterdrückungsoptionen. Er wechselt das Mikrofon und bei Bedarf zur detaillierten Einstellung. | Der Weg erfordert weder die Wahl eines Frequenzbereichs noch eine Dezibeleingabe; Beschriftungen beschreiben die Wirkung. Nach Festlegung von O-07 Bedienpfade und unveränderte Profile beim Ansichtswechsel automatisch prüfen. Ein Nutzungstest muss zusätzlich zeigen, dass Einsteiger die Wirkung und den aktiven Zustand verstehen. Beide Nachweise stehen aus. |
| A-28 | SS-072, SS-073, SS-074 | Ein sprechender oder bereits stummer Nutzer öffnet Audioeinstellungen, startet einen Tontest, schließt überlappende Ansichten in unterschiedlicher Reihenfolge und ändert währenddessen bewusst seinen Stummzustand. Mindestens zwei andere Clients beobachten Status und Audio. | U173: Input-/Output-Einstellungen erhalten Sprachübertragung, Wiedergabe und Präsenz. Ein ausdrücklicher Tontest sperrt die Übertragung und meldet nicht verfügbar. Sein Ende stellt den inzwischen gewählten Stumm-/PTT-Zustand wieder her. Wiederholung erzeugt keinen falschen Restore. |
| A-29 | SS-075, SS-076 | Mehrere Clients mit unterschiedlich lauten, gleichzeitig und nacheinander gesendeten Sprachbeiträgen; ein Hörer verändert Gesamt- und Personenlautstärken und wechselt Ausgabegeräte. | Ausgleich erfolgt je Stimme ohne Übersteuerung der Summe; gewollte Personenunterschiede und Gesamtlautstärke bleiben wirksam, andere Hörer bleiben unbeeinflusst. Stille wird nicht hochgezogen. Automatische Signalprüfungen ergänzen reale Hörtests. |
| A-30 | SS-077, SS-078 | Zwei Hosts und mehrere Clients verwenden gleiche Anzeigenamen, ändern sie während der Sitzung und starten neu. | Änderung betrifft die richtige Identität; bestehende Verbindung, Freigabe, Geräteprofil und Channel-Historie bleiben zugeordnet. Ungültige Eingaben werden verständlich abgewiesen, gespeicherte Namen werden wiederhergestellt. |
| A-31 | SS-079, SS-080, SS-081 | Zwei Hosts verwalten getrennte Radioeinträge; Wiedergabe, Stop, Quellenwechsel, Stream-Abbruch, Wiederverbindung und Host-Neustart mit lokalem kontrolliertem Streamserver. | CRUD bleibt hostgebunden. Ein Musik-Bot pro aktiver Wiedergabe; keine alten Reconnects nach Stop/Wechsel, verständlicher Fehlerzustand. Lautstärke und Stream-/Protokollgrenzen vor Umsetzung konkretisieren. |
| A-33 | SS-027, SS-066, SS-068, SS-074, SS-084, SS-086, SS-087 | Lokale oder entfernte PTT-Tasten bleiben gehalten, während das tatsächliche Mikrofon durch ausdrückliche Wahl oder Systemstandard wechselt. Weitere Fälle: Stummschaltung, offene Audioeinstellungen, spätere Freigabe und Loslassen aller Tasten. | Audiowerte stammen aus dem neuen Geräteprofil; Belegung und gewünschte PTT-Freigabe bleiben erhalten. Es ist kein erneuter Tastendruck nötig. Aktive Sperren verhindern weiterhin Versand. Alle Tasten losgelassen beendet die PTT-Freigabe. Mikrofonwechsel während gehaltener Taste und globale Eingabe auch mit echten Geräten prüfen. |
| A-34 | SS-044, SS-045, SS-063, SS-065, SS-088, SS-089 | Discovery bleibt aus. Client fragt Host über IPv4/IPv6 mit Standard- oder explizitem Port an. Host gibt einen reinen Client sowie einen anderen Host über Adresse vorab frei. Prüffälle: ungültige Adresse/Port, Nichterreichbarkeit, Ablehnung, Wartezeit, ausgeschaltete Anfragen, Neustart, erneute Verbindung und fremde Identität unter gleicher Adresse. | Direkter und gefundener Zugang haben dieselben Zugangsregeln. Erfolgreiche Vorabfreigabe speichert die tatsächliche Geräteidentität ohne vorherige Anfrage; Fehler erzeugen keine Freigabe. Identitätswechsel übernimmt keine gespeicherten Rechte. U40 schließt direkte Internetverbindungen ein; ersten Identitätsbezug und Erreichbarkeitsfehler nach O-14 prüfen. |
| A-35 | SS-090 | Mehrere Teilnehmer sprechen gleichzeitig und nacheinander; Lautheit und Tonhöhe variieren. Ein Teilnehmer wird stumm, abwesend oder getrennt. | Jedes Porträt reagiert auf die zugehörige Sprache; Bewegung umfasst Kopf oder Körper. Keine Sprechbewegung allein durch einen als offen gespeicherten Sendezustand. Fehlende/unsichere Merkmale erzeugen keine behauptete Gefühlsdiagnose. Pegel, Ablauf, stumme/abwesende Zustände, gespeichertes Abschalten und Mund-/Kopf-/Körperbewegung prüfen. Tonhöhenreaktion und Ausdruckswahl nach O-15. |
| A-36 | SS-011, SS-012, SS-091 | Feste Quellaufnahmen und Prüfsummen; 20 verschiedene Stimmen, 18 Musikaufnahmen und zwei Geräusche. Erweiterte Matrix: SNR -15/-10/-5/0/+5/+10/+20 dB, Mischungsspitzen -30/-18/-6 dBFS, reine Sprache, reine Störung und Stille. Drei Filterstärken durchlaufen den App-Codec und Empfangsmischer. | U88 ergänzt deterministische Breitbandimpulse von 1, 5 und 20 ms. Der schnelle Test umfasst 74 Fälle und 222 App-Durchläufe; die konfigurierte große Matrix 9.790 Fälle und 29.370 Varianten. Der ältere vollständige Lauf mit 8.521 Fällen belegt nicht die zusätzlichen Fälle. Vollständigkeit, Quellen, Pegel und alle Varianten müssen übereinstimmen; unvollständige Läufe schlagen fehl. Neue Stressfälle berichten grobe Sprachverluste als Diagnose, während die bisherigen Regressionstore unverändert gelten. Separater Vergleich vor dem Codec zeigt Verbesserungen und Verschlechterungen. Kein Hör-, Raum- oder allgemeiner Qualitätsnachweis. |
| A-37 | SS-012, SS-014, SS-066, SS-092 | Zwei Personen sprechen gleichzeitig in ein Mikrofon. Alle-Stimmen-Modus, Hauptstimmenmodus mit gelernter Person und Wechsel des Mikrofonprofils vergleichen. | Im Standardmodus beide gewünschten Stimmen erhalten; im Hauptstimmenmodus getrennte saubere Referenzen für Sprachverlust und Fremdstimmreste auswerten. Grundton/Frequenzspitzen sind keine Sprecheridentität. |
| A-38 | SS-060, SS-105, SS-106, SS-108 | Client spricht bei Host A, öffnet Chat B ohne und mit Freigabe/Passwort, schreibt in B und wird dort gesperrt. Er verlässt anschließend die Sprache bei A. | Kein Audio nach B, keine Teilnehmerdaten vor Freigabe, Text und Bann bleiben B zugeordnet. Chat A bleibt nach Sprach-Austritt offen. Reiner Textzugang wird verschlüsselt wiederverbunden und ist administrierbar. Einfacher Klick, Doppelklick und getrennte Entwürfe funktionieren über die UI. |
| A-39 | SS-024, SS-107, SS-108 | Gespeicherte kleine und lange Nachrichten öffnen; nach oben und unten scrollen, während weitere Nachrichten eingehen. Fenstergrenzen erreichen, Nachrichten ablaufen lassen, Channel und Fernmodus wechseln. | Neueste Seite ohne Volltransfer, Cursorreihenfolge und Byte-/Nachrichtengrenzen einhalten. Mausrad und Touch bewegen bereits geladene Nachrichten, auch über Nachrichtentext. Die äußere Channel-Liste bleibt dabei stehen. Bei unverändertem Inhalt und Fenster bleiben Inhaltshöhe und Scrollbalkengröße gleich. Größen- und Orientierungswechsel erhalten Leseposition und Entwurf. Auf Telefon und Tablet bleiben Eingabe und Senden bei geöffneter Bildschirmtastatur erreichbar. Beim Zurückkehren in einen Channel erscheint die neueste Seite ohne zusätzliche Scrollbewegung. Ältere Seiten nur auf Navigation, kein Sprung durch Statusmeldungen. Bilder nur im sichtbaren Bereich anfordern. Direkte und Fernansicht bleiben begrenzt; keine vertraulichen Reste nach Entzug. |
| A-40 | SS-109, SS-110, SS-111 | Neueres Avatar-Profil laden, Anmeldung an einem Host mit altem Avatar-Vertrag, Historie senden, Sprache verlassen, vollständig trennen und Host neu starten. | Anmeldung enthält bekannten Ersatz plus Original-ID. Neuere Hosts behalten die Original-ID in der Historie. Reiner Textzugang bleibt online; Disconnect führt zum grauen, stehenden Schlafporträt. Entzug löscht Online-Daten. Footer ohne doppeltes Porträt oder Erfolgsstatus. |
| A-41 | U61 | Separater Host-Prozess und 64 Clients über echte TLS-/UDP-Verbindungen. Passive Empfänger sind auf zwei weitere Prozesse mit eigenen nativen Netzwerklaufzeiten verteilt. Alle senden einmal, danach vier gleichzeitig mindestens zehn Sekunden mit 20-ms-Frames. Beide Varianten mit normalen und um 45 ms verzögerten Audio-Callbacks prüfen. | Der erste Austausch liefert jedem Client 63 Pakete. Im Dauerbetrieb erhält jeder Zuhörer mindestens 95 Prozent seiner Pakete. Wiedergabe und hörbare Frames erreichen jeweils mindestens 90 Prozent. Roster, Textzugriff bei voller Sprachbelegung, gemeinsame Zuschauerplätze, Identitätsersatz und erneuter Beitritt bleiben korrekt. Danach sind 32 Sprachmitglieder übrig. Instrumentierte Builds prüfen dieselben Pakete mit zustellungsabhängiger Taktung. Release-Builds prüfen Echtzeit. Keine Zusage für 64 gleichzeitig dauerhaft sprechende Teilnehmer oder beliebige Host-Hardware. |
| A-42 | SS-112 | Fünf TLS-Geräte, zwei Quellen, ein gesunder und ein über einen verzögerten TCP-/UDP-Proxy empfangender Client. | Kurze Störung ohne Wechsel; alle vier reduzierten Bitraten ergeben dekodierbares Audio, gesunder Empfänger unveränderte Originalpakete. Zehn gute Proben pro Erholungsstufe; Austritt setzt Anzeige zurück. |
| A-43 | SS-113 | Profiländerung eines reinen Textclients, Anzeige bei einem zweiten Client, Disconnect und Host-Neustart; echte QML-Nachrichtenansicht. | Alte Nachrichten zeigen neues Profil; Inhalt und TTL bleiben gleich. Eigene Nachrichten rechts, fremde links; bereits sichtbare Delegates aktualisieren sich. |
| A-44 | SS-003, SS-115, SS-116 | Zwei Hosts bieten einem authentisierten Textclient Kontrolle an, Auswahl und Wechsel, Chat als Ziel, Widerruf, Reconnect und gespeicherte Angebote. Initialisierung eines Hosts ohne Sprachbeitritt. | Keine Client-Anfrage und kein automatischer Fernmodus durch ein bloßes Angebot. Bei Fernsteuerung keine eigene Nutzerteilnahme; der eigene Host bleibt verfügbar. |
| A-45 | SS-114, SS-117, SS-118, SS-119, SS-120 | QML-Ansicht klein/groß, Kleiderschrank, Themes und Einstellungen prüfen. Input/Output erhalten den gewählten Sendezustand nach U173. | Automatisierte UI- und Profiltests; OS-Berechtigungsdialog und Hardwareaufnahme bleiben native manuelle Nachweise. |
| A-46 | SS-140 | Loopback-Discovery mit doppeltem Endpunkt, gespeichertem Host, Umbenennung, Entfernen und anderem Port; QML-Panel mit 48 neuen Endpunkten bei 360 und 520 Pixel Breite, anschließend weiterer neu entdeckter Host. | Ein Angebot pro Endpunkt; gespeicherte Hosts fehlen. Die letzte Zeile ist scrollbar erreichbar, die Adresseingabe bleibt sichtbar. Regelmäßige Discovery und neu hinzukommende Hosts erhalten die Scrollposition. |
| A-47 | SS-141 | Produktionsprozess mit JSON/Properties, Standarddateien neben ausführbarer Datei bzw. macOS-App, anderem Arbeitsverzeichnis, Umgebung und Parametern. Freigabe, Bann, vier Passwortquellen, TLS-Zugang und Neustart. Fehlerhafte Werte und nicht schreibbarer Speicher. | Höhere Ebenen überschreiben niedrigere; config/application.properties überschreibt die direkte Datei. -f ersetzt die Standardwahl. Persönliche Dateien bleiben bytegleich, kein GUI-Plugin wird geladen. Passwortschutz besteht bereits beim ersten Beitritt; Status gibt keine Geheimnisse aus. |
| A-48 | SS-115, SS-138 | Steuergerät mit Textzugang zu zwei Hosts und eigener aktiver Sprache wechselt zu einem erlaubten Fernsteuerziel. | Eigene Text- und Sprachmitgliedschaften verschwinden aus allen drei Hosts; eigener Chat und Audio sind gesperrt. Eigener Host bleibt aktiv. Remote-Chat verwendet die Zielidentität. Headless-Nachrichten verwenden den System-Bot ohne eigene Mitgliedschaft. |
| A-49 | SS-142 | Vier TLS-Geräte, gespeicherte Steuerrechte, Ziel wechselt selbst in Fernsteuerung und später zurück, anschließend Headless-Neustart. | Angebot verschwindet während der Nichtverfügbarkeit. Aktive Controller warten und verbinden sich danach erneut. Gespeicherte Rechte bleiben unverändert. |
| A-50 | SS-138, SS-139 | System-Bot-Ankündigung über echte TLS-Verbindung; englische und arabische QML-Chatansicht, Sprachwechsel in schmalen Settings. | Mitgliedschaftsmeldungen bleiben Klartext, Ankündigungen unterstützen Markdown und Links. Eigene Nachrichten bleiben rechts, Bot erhält keine persönliche Identität. Arabisch spiegelt Settings, Englisch stellt die Richtung wieder her. |
| A-51 | SS-143 | Produktionsserver mit nicht erreichbarem D-Bus und Schlüsseldatei aus Properties, Umgebung und Parametern; Passwort, Chat, Radio, Neustart und zweiter paralleler Server. Zusätzlich vier konkurrierende Erzeuger, falsche Rechte, fremder Besitzer, Symlink, FIFO, Verzeichnis, beschädigte und verlorene Datei. | Gleiche Geräteidentität und entschlüsselbare Historie nach Neustart, kein persönlicher Teilnehmer. Atomisch genau eine gespeicherte Identität, keine überschriebenen Schlüssel. Unsicherer Speicher und doppelte Verwendung stoppen den Dienststart. |
| A-52 | SS-144 | Installierte Desktop-App ohne Entwickler-Suchpfade starten und App-/Paketicon prüfen. | Iconressource vorhanden und renderbar, macOS-Bundle verweist auf enthaltenes ICNS, Linux-Desktopdatei und Icon werden installiert. Windows-Ressource gesondert im Windows-Build prüfen. |
| A-53 | SS-145 | Kontrollierte Hosts innerhalb/außerhalb der bestätigten Spanne, mehrere Endpunkte derselben Identität, gespeicherte Hosts und geschlossener Dialog. | Nur neue Hosts erscheinen einmal; Endpunkte außerhalb bleiben manuell nutzbar; Suchaufträge und Ressourcen enden beim Schließen. Funde bleiben während des offenen Dialogs auch ohne Multicast erhalten, solange sie erreichbar sind. |
| A-54 | SS-146, SS-147, SS-148, SS-149 | Eingebetteter Katalog und lokaler Streamserver mit Audiostream, HTML-Fehlerseite, Stille, Ausfall, Redirect und wiederholter manueller URL; zwei Empfänger. | Ein Bot, persistenter Name, reale Audiofreigabe vor Speicherung, stabile Suchreihenfolge; Musik-Absenkung nur am gewählten Empfänger. Keine externen Sender für reproduzierbare Vertragstests voraussetzen. |
| A-55 | SS-150, SS-151, SS-152 | Live-Nachricht, eigene Nachricht, Historie/Reconnect, Berechtigungsablehnung; saubere CI-Umgebung; gültiges, beschädigtes und falsch signiertes Update. | Keine doppelten Benachrichtigungen und keine Installation ungeprüfter Updates. Auslöser nach U83, native Berechtigungen, installierte Pakete und Update-Verifikation nach O-20 prüfen. |
| A-56 | SS-153 | About öffnen, wechseln, erneut öffnen, Fenster verkleinern und jeden Projekt-/Support-Link aktivieren. | Logo und Build-Version sichtbar; keine unmittelbar wiederholten Sätze; keine unerwarteten Browseraufrufe oder Audiozustandsänderungen. Kompakte und übersetzte Settings-Layouts sowie alle Projekt- und Support-Linkziele über echte QML-Bedienung prüfen. |
| A-57 | SS-120, SS-123 | Eigene Channel-Info über das Channel-Menü öffnen, Name/Port/TTL/Auto-Beitritt ändern, fremden Host anzeigen und kleine Fenster prüfen. | Vier allgemeine Settings-Tabs, keine doppelte Host-Seite. Keine Sendesperre durch Channel-Info; fremde Host-Einstellungen und Fernsteuerungsrechte bleiben unverändert. Systembeitritt/-austritt und Kick verwenden kurze Texte ohne "voice"; reine Chat-Verbindungen erzeugen weiterhin kein Ereignis. |
| A-58 | SS-141, SS-154 | Headless mit deaktivierten Desktop-Anfragen starten. Über Link und Direktverbindung mit und ohne Passwort anfragen, freigeben, sperren und neu starten. | Neue Geräte warten auf Freigabe. Sperren und Freigaben bleiben erhalten. Ein explizites Abschalten der Anfragen ist im Headless-Modus ungültig. Die Desktop-Einstellung bleibt unverändert. |
| A-59 | SS-046, SS-098, SS-119, SS-140 | Zwei echte TLS-Clients erzeugen eine Anfrage; Footer, Inspect und Ablehnung bei 360 Pixel Breite bedienen. Alle 20 Avatare auswählen, durch die Auswahl wischen und Radiobewegung mit kontrollierter Zeit prüfen. | Geräteangaben sichtbar ohne Zugang freizugeben; Approve erlaubt Zugang, Deny schließt Inspect ohne Zugang. Wischen scrollt ohne unbeabsichtigte Auswahl. Porträts sind geladen und unterscheidbar, die Auswahl bleibt gespeichert. Radio behält seinen Aktivitätsrahmen und lange Animationspausen. |
| A-60 | SS-098, SS-155, SS-156 | Avatarreihe mehrfach in beide Richtungen über den Katalogrand bewegen, Maus-/Trackpadrad und Tastatur nutzen; IDs und Endpunkte per Standard-Kopierbefehl übernehmen; Internet-Hilfe aufklappen und Links anklicken. | Auswahl bleibt beim Scrollen erhalten; Delegate-Anzahl wächst nicht mit Umläufen. Kopierter Text entspricht den angezeigten Daten. IPv6 mit Port bleibt eindeutig. Hilfe öffnet ohne Browseraufruf; erst explizite Linkaktionen verlassen die App. |
| A-61 | SS-157, SS-159, SS-161, SS-163 | Kostenloser Besitzer und Gast einschließlich Store-Build sowie nicht freigegebenes Gerät. Quelle wählen, OS-Freigabe erlauben/ablehnen, lokale Vorschau vor ausdrücklichem Sendestart prüfen, Vorschau und Betrachter öffnen, Größe ändern. Local source previews send no video or audio. The publisher reuses captured frames without subscribing to or playing back its own stream. Its overlay reports aggregate video payload kbit/s across recipients, excluding transport headers. Stopping or cancelling clears local frames. Besitzer wechselt seinen Sprachchannel, Gäste verlieren ihre Verbindung und verbinden neu. Bildschirmfreigabe mit/ohne Ton bei laufendem beziehungsweise pausiertem Radio starten, Ton umschalten und Freigabe beenden. Radio während einer laufenden Freigabe zu starten versuchen. Parallel Radio in einem anderen eigenen Channel abspielen. | Berechtigte Gäste sehen die Freigabe kostenlos, dürfen hier selbst nicht senden. Stream und Radio gehören zum Host-Channel und laufen unabhängig von seiner Nutzerteilnahme. Nur gewählte Quelle sichtbar; unberechtigtes Gerät erhält keine Vorschau/Frames. Ablehnung erzeugt keine Übertragung. Bildschirmton folgt dem Musikregler. U123: Vorschau und separates Fenster derselben Quelle teilen den Empfang; eine zweite Quelle und gleichzeitiges Senden werden abgewiesen. Nach Schließen des letzten Betrachters ist Senden wieder möglich, nach Sendestopp wieder Zuschauen. Bildschirmton nur im zugehörigen Sprachchannel oder im separaten Videofenster, nicht allein durch die Vorschau. Im selben Channel laufen Bildschirmfreigabe und Radio niemals gleichzeitig. Zuvor laufendes Radio pausiert während der gesamten Freigabe, auch ohne Ton; Abschalten des Bildschirmtons setzt Radio nicht fort. Erst nach Ende der Freigabe läuft zuvor aktives Radio wieder, zuvor pausiertes Radio startet nicht. Radio in einem anderen Channel läuft währenddessen weiter. Nach App-Neustart keine Bilder oder Bildschirmton vor ausdrücklichem Start. Nach Schließen des gewählten Fensters oder Entfernen des gewählten Bildschirms ebenfalls stoppen; kein automatischer Quellenwechsel oder Wiederanlauf bei Rückkehr. |
| A-62 | SS-158, SS-162, SS-170, SS-171 | Exercise the production GitHub login and headless entitlement path against a stateful local HTTPS server. Add multiple selected-tier payments, unrelated payments, expired payments and refunds. Include pagination, duplicate/conflicting events, contributor removal, renamed accounts, account switch, token rotation and four independent devices. Control UTC time and observe completion signals. | `license_contract` verifies the selected tier and original payment date, no extension from rereads, daily checks, seven-day offline and paid expiry, HTTP 429/5xx, malformed/partial GraphQL, TLS rejection, corrupt storage, concurrent desktop/headless reads and failed persistence. Confirmed rejection disables extras and retains channel data. Tokens are absent from command output. `channel_controls` checks sign-in/pending/signed-in presentation in narrow English, German and Arabic layouts. Live device-code issuance and the exact production query are verified separately. Synthetic events do not establish settlement or refund correlation beyond the public API. |
| A-63 | SS-004, SS-098, SS-159, SS-160 | Store- und Direktpakete ohne/mit gültiger Freischaltung, importierte Einstellungen, mehr als zehn gespeicherte Channels, alle Avatar-Auswahlen und fremde Supporter-Avatare. | Store enthält weder Kauf- noch Aktivierungsweg. Kostenlose Nutzer behalten Sprache, Chat, Radio und Fernsteuerung ohne Kaufaufforderung. Zehn Katalog-Avatare und drei eigene Channels frei; fremde Avatare und beliebig viele gespeicherte/besuchte Channels bleiben sichtbar. Die normale Auswahl enthält nur verfügbare Figuren, die Supporter-Vorschau bleibt farbig und nur Offline-Mitglieder werden grau. Ablauf zeigt einen stabilen kostenlosen Ersatz ohne die gespeicherte Auswahl zu überschreiben; erneute Freischaltung stellt sie wieder her, sofern sie nicht geändert wurde. Anlage und Entfernung zusätzlicher Channels mit getrennten Zugängen, Historien und Radios, unveränderter Benutzeridentität und weiterhin nur einer eigenen Sprach-Teilnahme nach U102 prüfen. Grenzen nach SS-004 prüfen. Nach Ablauf bleiben Channels, bestehende Türen, Tiere und aktive Übertragungen erhalten. Oberhalb von drei Channels ist im Büro nur Abbau möglich. Löschen erfordert die Bestätigung des Hosts. |
| A-64 | SS-112, SS-157, SS-164 | Ein sendender Host und mindestens zwei berechtigte Zuschauer mit gleichzeitigem Sprachverkehr. Nur einen echten Empfangsweg mit kontrollierter Bandbreite, Verzögerung und Paketverlust belasten; danach stabilisieren. Kurze und anhaltende Störungen, Vorschau, großer Betrachter und Reconnect prüfen. Einen gemeinsamen Host-Uplink-Engpass gesondert erzeugen. | Gemessene übertragene Videodaten und dekodierte Bilder belegen die Anpassung am betroffenen Empfänger; die Anzeige entspricht dem Empfang. Der unabhängig ausreichend versorgte Zuschauer behält seine Stufe. Nach stabiler Erholung steigt die Qualität wieder, ohne zwischen Stufen zu pendeln. Reconnect übernimmt keinen veralteten Qualitätsstatus. Sprachzustellung, Rückstau und Ressourcenlast mitmessen; gemeinsame Grenzen und Sprachpriorität nach O-22 einhalten. |
| A-65 | SS-165 | Real TLS peers exchange unknown hello fields/capabilities and a future message, then a supported command. Exercise encrypted future chat kinds in both directions, including without fields required only by known kinds. Repeat before admission and with malformed capabilities, message types and known payloads. | Admitted peers remain usable; pending and malformed peers are disconnected. Optional traffic follows capability intersection. Legacy handshakes still work. |
| A-66 | U117, SS-166 | Same certificate reconnects from IPv4 and IPv6 source addresses; a new certificate repeats the connection. Change runtime audio readiness and render portraits at 32/48/64 pixels. | Existing approval survives the source-address change; a different key needs approval. Both mute badges propagate to another client without changing saved mute/deafen intent. |
| A-67 | SS-138 | Read latest/older/newer history in two own channels, expire messages, submit invalid cursors, and change/remove passwords while connected clients remain present. Force persistence failure and remove a channel during password hashing. | Bounded pages remain isolated; expired content is absent. Each command returns one success or failure, success follows persistence, failure retains the old password, and headless never joins as a user. A stalled stdout reader must not interrupt network chat; replies resume in order after draining, including queued commands after stdin closes. Closed stdout terminates instead of hanging. |
| A-68 | SS-024, SS-159, SS-160 | Free and Supporter hosts select retention in UI and CLI; free clients read 90/180/360-day records; license expires; host restarts; controlled time reaches expiry; old-capability peers join; storage fills. | New durations are enforced by the host entitlement, existing expiry never changes, baseline chat/voice remains usable, pages/cache stay bounded and failed writes preserve committed history. Public storage, TLS, CLI and UI regressions cover this contract; current platform packaging evidence belongs to the release gate. |
| A-69 | SS-100, SS-150 | Three admitted voice clients observe joins, normal leaves, kick, ban and a System announcement; repeat with another active channel, history replay, disabled sounds, deafen and headless. | All affected listeners receive the correct event kind once; a kicked/banned member retains its own event cue; roster changes do not add a generic leave cue for that same event. Announcements differ from human chat. No historical, unrelated-channel or disabled playback. Public TLS tests cover two remaining listeners, both removed clients, observers, coalesced kick/ban, unknown fields and subsequent rosters. Announcement/history and output/deafen tests are automated. Native notification permission/Focus delivery still needs a real-device check. |
| A-70 | U138 | Generate a device handoff from successful, failing, skipped or absent JUnit evidence; record partial human outcomes and prepare another build with changed docs, source, runtime or device context. | Never infer a physical pass. Preserve original outcome/build/time only for unchanged scoped inputs and context. Unknown runtime changes reopen checks. Reject malformed receipts/reports and keep untrusted notes inert. No recording, upload or new app runtime dependency. |
| A-71 | SS-172, SS-173 | the same peers exchange messages on two physical hosts, switch channels, rename profiles and open an empty composer. Expire the last message with and without an active draft. | Separate host histories remain separate. Channel changes preserve the host-scoped conversation. Only nonempty conversations and folders appear in the persistent list. The active draft survives expiry. |
| A-72 | SS-174, SS-175 | queue a message for an offline recipient, restart the host, change private TTL, repeat submission, fail history and permission writes independently, interrupt bounded cleanup and advance a controlled clock beyond expiry. | One durable receipt with its original expiry. No success before persistence. No delivery after expiry. Channel TTL changes do not affect private TTL. A failed message commit retains the sender's draft. A committed receipt remains acknowledged and discoverable even when permission metadata cannot be saved. Restart resumes expired-data cleanup without a reader. Yearly contact cleanup cannot delete unexpired receipts. A transient history-read failure must not publish an empty conversation. |
| A-73 | SS-176 | two peers use a third device as host while another admitted client requests, substitutes or replays their private content. Reconnect with retained and replaced peer identities. | The intended peers decrypt only authenticated content for their conversation. The relay and unrelated member have no content key. Invalid key identity, substituted recipient and tampered content are rejected without a host-readable fallback. |
| A-74 | SS-177 | send private images with metadata, alpha, corrupt input and exceeded limits. A modified sender bypasses sanitation. | Valid images retain pixels and alpha without source metadata. Failure does not upload the original. Recipient validation rejects invalid decrypted content. Host storage contains no plaintext attachment. Existing channel sanitation remains host-side. |
| A-75 | SS-178 | an authorized controller opens, pages and sends in the target's private chat. Repeat after target switch, grant revocation and disconnect, and attempt an ungranted identity or conversation. | Reading and sending work without a second grant and use the target identity. Private keys are not exported to the controller. Unrelated conversations remain inaccessible. Revoked views are cleared and stale actions rejected. The controller does not join or transmit microphone audio. |
| A-76 | SS-093, SS-179 | impose and remove a supported restriction while the affected peer is connected, offline or reconnecting. Restart the authority, repeat an operation, fail persistence and retain another applicable restriction. | Only the owning authority can remove its restriction. The peer sees the committed current state and scope without duplicate notifications, stale blocked state or a false access-restored indication. Offline reconciliation works without access to restricted content. Approval and password requirements remain enforced. |
| A-77 | SS-172, SS-180 | known peers start a private chat, one is offline, either blocks, both block and one unblocks. Reconnect, restart, expire every message and repeat through another channel of the same host. Apply a channel ban independently. | No second conversation request. A private block stops new messages in both directions until all applicable blocks are removed, survives restart and stays manageable without a chat-list entry. Old content follows TTL. An unblocked conversation does not bypass channel access checks. Channel moderation and private block state remain independent. Unrelated peers cannot initiate a private chat merely by guessing an identity. |
| A-78 | SS-181 | change each output slider with pointer, keyboard and accessibility controls, drag repeatedly, restore a device profile, reject a value and mute or remove output. | One short cue at the chosen category level after an accepted edit. No cue during dragging, profile restoration, rejection, mute or zero volume. No capture or conversation-state change. |
| A-79 | SS-182 | create single-choice and limited multiple-choice polls, vote and change a vote, rename/add/delete an option, close and delete a poll. | Planned: enforce host management and selection limits, display aggregate counts only, preserve unrelated votes on edit and reject votes after closing. Extend with O-29 lifecycle, compatibility and reconnect decisions before implementation. |
| A-80 | SS-183, SS-184 | Rejoin repeatedly, restart a host on a new port, connect two separate TS3 identities, send channel/private text, deny and retry a channel password, exercise PTT and duplicate audio packets, then disconnect. | No duplicate join events or overwritten identity. Acknowledgement precedes sent-message display. PTT release, mute, server speaking restrictions and deafen are enforced. Private peers use stable identities. No audio is replayed to its sender. Invalid endpoints and unsupported codecs produce a diagnostic. |
| A-81 | SS-094, U176 | Collapse a connected host, receive a message, rename its owner, search for a channel, clear search and reopen with the keyboard. Render external client symbols with mute badges and SquadSpeak portraits without a provider badge. | Voice and drafts survive. Hidden messages remain unread until actually viewed. Search restores the previous disclosure state. Host and client symbols remain independent, readable and separate from portrait artwork. |
| A-82 | SS-176, SS-180, SS-186, SS-187 | A blocked peer bypasses its client UI and sends a valid private envelope directly. It then tries to lift the other peer's block. Fail storage during block and unblock. Inspect provider-specific controls and any future report flow. | The host rejects new blocked content and derives block ownership from the authenticated connection. Failed persistence keeps the committed state and reports failure. Native private blocks and channel restrictions reuse A-76/A-77. TS3 blocking and report submission remain gaps, not inferred passes. Any future report requires recipient/content confirmation and must not silently expose unrelated messages or recordings. |
