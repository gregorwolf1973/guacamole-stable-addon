# Changelog

## 1.0.0 - 2026-04-28

### Initial release

- Apache Guacamole 1.5.5
- FreeRDP 2.11.7 from source (fixes ignore-cert bug present in Ubuntu 22.04 FreeRDP 2.6.1)
- guacamole-server 1.5.5 from source
- Tomcat 9.0.99
- PostgreSQL 14 embedded
- Home Assistant Ingress support
- Multi-architecture: aarch64, amd64

## 1.0.1 - 2026-04-28

### Fixed
- Build error: removed `libavresample-dev` (no longer in Ubuntu 22.04 since FFmpeg 5.0)
- Reduced FreeRDP build dependencies to minimum needed for guacd (no X11/Wayland frontends)
- FreeRDP now builds without X11/PulseAudio/ALSA/CUPS/FFmpeg — guacd does not need them

## 1.0.2 - 2026-04-28

### Fixed
- FreeRDP build now uses full feature set (X11, PulseAudio, ALSA, CUPS, FFmpeg, GSM, FAAD2)
- Previous minimal build sent malformed RDP packets (TLS Client Hello without preceding X.224 CR-TPDU)
- guacd's FreeRDP plugins (guac-common-svc, guacai, etc.) now installed into `/opt/freerdp/lib/freerdp2/` so FreeRDP can load them at runtime

## 1.0.3 - 2026-04-28

### Added
- TOTP (2FA) support via guacamole-auth-totp extension
- New option `totp_enabled` (true/false) in Add-on configuration
- When enabled: users must enroll their TOTP app (Google Authenticator, Aegis, etc.) on first login

## 1.0.4 - 2026-04-28

### Fixed
- TOTP extension is now properly enabled/disabled based on `totp_enabled` option
- Previously the JAR was always loaded regardless of the config setting, locking out users when disabled
- TOTP JAR is now bundled in `/opt/guacamole-bundled/` and copied to active extensions folder only when enabled
- When `totp_enabled` is set to `false`, all `guac-totp-*` user attributes are cleaned from the database, allowing password-only login

## 1.0.5 - 2026-09-12

### Changed
- FreeRDP 2.11.7 → 2.11.8 (letztes 2.x-Release, nur Bugfix-Backports)
- Tomcat 9.0.99 → 9.0.121
- PostgreSQL JDBC-Treiber 42.7.3 → 42.7.13 (enthält u. a. den SCRAM-Channel-Binding-Fix)

### Fixed
- Sauberes Herunterfahren: Tomcat wurde per `exec` gestartet, wodurch der SIGTERM-Handler nie lief und guacd/PostgreSQL beim Stoppen des Add-ons hart beendet wurden. Tomcat läuft jetzt als überwachter Kindprozess, beim Stop werden Tomcat, guacd und PostgreSQL geordnet beendet.
- Beendet sich Tomcat von selbst, werden guacd und PostgreSQL ebenfalls gestoppt statt weiterzulaufen.
- Besitzer/Rechte von `/data/postgres` werden bei jedem Start korrigiert (z. B. nach einer Backup-Wiederherstellung).
- `.gitattributes`: `run.sh` wird immer mit LF-Zeilenenden ausgecheckt.

### Docs
- README: Option `totp_enabled` dokumentiert.

## 1.0.6 - 2026-09-13

### Fixed
- Build repariert. FreeRDP 2.11.8 wird von guacd abgelehnt: dessen configure
  erkennt die Quelle als Entwicklungsversion und bricht mit
  "PLEASE USE A RELEASED VERSION OF FREERDP" ab. FreeRDP bleibt daher bei
  2.11.7. Die Updates von Tomcat (9.0.121) und PostgreSQL-JDBC (42.7.13)
  sowie das saubere Herunterfahren aus 1.0.5 bleiben erhalten.

## 1.0.7 - 2026-11-15

### Changed
- Tomcat 9.0.121 → 9.0.124 und PostgreSQL-JDBC 42.7.13 → 42.7.14
  (Fehler- und Sicherheitskorrekturen). Guacamole bleibt bewusst bei 1.5.5
  mit FreeRDP 2.11.7.

## 1.1.0 - 2026-11-25

### Added
- Neue Option `ingress_ohne_anmeldung` (Vorgabe `true`): Der Zugang über die
  HA-Seitenleiste (Ingress) meldet automatisch als `guacadmin` an. Der direkte
  Port 8080 verlangt weiterhin die normale Guacamole-Anmeldung.
- Technik: nginx als Vorschalt-Server. Port 8080 = direkter Zugang (der
  Anmelde-Header `X-Guac-Ingress-User` wird immer geleert), Port 8099 =
  Ingress (nur vom HA-Supervisor 172.30.32.2 erreichbar, setzt den Header).
  Tomcat lauscht nur noch auf 127.0.0.1:8081. Offizielle Erweiterung
  `guacamole-auth-header` 1.5.5 (`http-auth-header`), nur aktiv bei `true`.
- `ingress_port` ist jetzt 8099. WebSocket-Tunnel laufen durch nginx.

### Hinweis
- Mit `totp_enabled: true` kann Guacamole auch beim Ingress-Zugang noch nach
  dem Code fragen; das ist unkritisch.
- Wer `ingress_ohne_anmeldung` nicht will, setzt die Option auf `false`.

## 1.2.0 - 2026-12-03

### Added
- Neue Option `bildschirmtastatur_eingeklappt` (Vorgabe `true`): Die
  Bildschirmtastatur ist in jedem Browser beim ersten Öffnen eingeschaltet,
  startet aber eingeklappt. Ein runder Knopf rechts unten klappt sie auf und
  zu (praktisch auf Handy und Tablet). Eine eigene Wahl der Eingabemethode im
  Menü oder in den Einstellungen bleibt erhalten.
- Technik: kleine Guacamole-Erweiterung (`guacamole-stable-tastatur.jar`,
  nur JS/CSS), nur aktiv bei `true`.

## 1.3.0 - 2026-12-04

### Changed
- Neue Option `tastatur_art` (Vorgabe `tablet`): Statt der
  Guacamole-Bildschirmtastatur öffnet der runde Knopf jetzt die normale
  Tastatur des Tablets/Handys (Guacamole-Texteingabe mit Leiste für Strg,
  Alt, Esc, Tab). Mit `guacamole` gibt es wieder die Bildschirmtastatur.
- Browser, die mit 1.2.0 auf die Bildschirmtastatur gestellt wurden, wechseln
  einmalig auf die neue Vorgabe.

## 1.4.0 - 2026-12-20

### Changed
- Apache Guacamole 1.6.0 (Web-Client, guacd, JDBC-, TOTP- und Header-Erweiterung).
  FreeRDP bleibt bei 2.11.7.
- guacd nutzt jetzt den RDP-Grafikweg GFX (abschaltbar je Verbindung mit
  „Disable graphics pipeline“).

### Fixed
- Ton von GNOME Remote Desktop (Linux-PC) kommt jetzt an. GNOME schickt Ton
  nur bei GFX und nur über den dynamischen Kanal `AUDIO_PLAYBACK_DVC`
  (Protokollversion 8, Wave2-Pakete). Guacamole kann das bisher nicht, daher
  ein eigener guacd-Patch (`patches/guacd-audio-playback-dvc.patch`, neues
  FreeRDP-Plugin `guacsnd`). Der bisherige Tonweg für Windows bleibt.

### Upgrade
- Bestehende Datenbanken werden beim ersten Start automatisch auf das Schema
  1.6.0 gehoben (neues Recht `AUDIT`). Vorher legt das Add-on eine Sicherung
  `/data/guacamole_db-vor-1.6.0-<Datum>.sql` an.

## 1.4.1 - 2026-12-26

### Fixed
- Abbrüche auf Tablet und Handy beim Tippen: Guacamole ruft bei jeder
  Größenänderung (Gerätetastatur auf/zu, Enter) erneut „verbinden“ auf.
  Manchmal lief dadurch ein zweiter Aufbau auf derselben Verbindung, beide
  verstummten, und nach 15 Sekunden trennte der Server mit „User is not
  responding“. Eine kleine, immer aktive Erweiterung
  (`guacamole-stable-verbindung.jar`) lässt jede Verbindung nur noch einmal
  aufbauen. „Neu verbinden“ und Neuladen gehen wie bisher.
