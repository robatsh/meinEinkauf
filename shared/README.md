# mein_einkauf_shared

Gemeinsames Dart-Paket für App und Server:

- `Hlc`, `HlcClock` – hybride logische Uhr für die Konfliktregel.
- `SyncChange`, `SyncRequest`, `SyncResponse` – Sync-Protokoll v1
  (Beschreibung in `lib/src/protocol.dart`).
- `HouseholdKey`, `RecordCipher` – Ende-zu-Ende-Verschlüsselung der
  Feldgruppen mit AES-256-GCM.
- `InviteLink` – Einladungslink mit Haushaltsschlüssel im URL-Fragment.

Regeln: Datensatztypen, Feldgruppen und Inhaltsschlüssel werden nie
umbenannt oder entfernt, nur ergänzt.

```sh
dart pub get
dart test
```
