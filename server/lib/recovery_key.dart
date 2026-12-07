part of 'accounts.dart';

enum RecoveryStatus { stored, noKey, epochConflict }

/// Name, unter dem der Wiederherstellungsschlüssel in der Geräteliste steht.
const recoveryDeviceName = 'Wiederherstellungsschlüssel';

/// Name des Kontoschlüssels in der Sitzungstabelle.
const accountKeyName = 'Kontoschlüssel';

/// Werte der Spalte `sessions.recovery`: 0 echtes Gerät, sonst ein
/// Schlüssel ohne nutzbares Token.
const recoveryKind = 1;
const accountKeyKind = 2;

/// Wiederherstellungsschlüssel: Ausweg, wenn kein Gerät mehr angemeldet
/// ist (etwa wer allein nutzt und sein Handy verliert).
///
/// Technisch ein Gerät auf Papier: Die App erzeugt aus einem Code, den nur
/// der Nutzer kennt, ein Schlüsselpaar und hinterlegt den öffentlichen
/// Teil. Der Server führt ihn als Sitzung ohne nutzbares Token
/// (`recovery = 1`), daher bekommt er bei jedem Schlüsselwechsel wie jedes
/// Gerät einen Umschlag. Zusätzlich legt ein Gerät des Kontos je Haushalt
/// einmal den ganzen Schlüsselbund ab (`recovery_rings`), damit auch
/// ältere Einträge lesbar bleiben. Der Server kann beides nicht öffnen.
///
/// Abrufen darf ihn nur das eigene, angemeldete Konto; der Code allein
/// reicht also nicht, das Passwort allein auch nicht.
///
/// Genauso arbeitet der Kontoschlüssel ([accountKeyKind]): Sein
/// Schlüsselpaar leitet die App aus E-Mail und Passwort ab
/// ([AccountSecret]); wer sich anmeldet, öffnet damit alle Haushalte.
extension RecoveryKeys on Accounts {
  Row? recoveryKey(String accountId, [int kind = recoveryKind]) => db.select(
    'SELECT id, public_key, created_at FROM sessions '
    'WHERE account_id = ? AND recovery = ?',
    [accountId, kind],
  ).firstOrNull;

  /// Haushalte, für die der ganze Schlüsselbund hinterlegt ist.
  List<String> recoveryHouseholds(
    String accountId, [
    int kind = recoveryKind,
  ]) => [
    for (final row in db.select(
      'SELECT r.household_id FROM recovery_rings r '
      'JOIN sessions s ON s.id = r.session_id '
      'WHERE s.account_id = ? AND s.recovery = ? ORDER BY r.household_id',
      [accountId, kind],
    ))
      row['household_id'] as String,
  ];

  /// Setzt den Kontoschlüssel; ein anderer bisheriger fällt samt seinen
  /// Schlüsselbunden weg (ohne Schlüsselwechsel: er hing am Passwort).
  void setAccountKey(String accountId, String publicKey) => _transaction(() {
    if (recoveryKey(accountId, accountKeyKind)?['public_key'] == publicKey) {
      return;
    }
    _replaceAccountKey(accountId, publicKey);
  });

  /// Legt einen (neuen) Wiederherstellungsschlüssel an; ein alter wird
  /// ungültig und seine Haushalte wechseln den Schlüssel. Liefert die ID.
  String setRecoveryKey(String accountId, String publicKey) => _transaction(() {
    if (_dropRecoveryKey(accountId)) _requestRotation(accountId);
    return _insertKey(accountId, publicKey, recoveryKind);
  });

  String _insertKey(String accountId, String publicKey, int kind) {
    final id = Accounts.randomToken(16);
    final now = Accounts._now;
    db.execute(
      'INSERT INTO sessions (token_hash, id, account_id, device_name, '
      'created_at, last_seen_at, expires_at, public_key, recovery) '
      'VALUES (?, ?, ?, ?, ?, ?, NULL, ?, ?)',
      [
        // Ein Token, das nie jemand bekommt: niemand meldet sich damit an.
        Accounts._tokenHash(Accounts.randomToken(32)),
        id,
        accountId,
        kind == accountKeyKind ? accountKeyName : recoveryDeviceName,
        now,
        now,
        publicKey,
        kind,
      ],
    );
    return id;
  }

  bool deleteRecoveryKey(String accountId) => _transaction(() {
    if (!_dropRecoveryKey(accountId)) return false;
    _requestRotation(accountId);
    return true;
  });

  bool _dropRecoveryKey(String accountId, [int kind = recoveryKind]) {
    db.execute('DELETE FROM sessions WHERE account_id = ? AND recovery = ?', [
      accountId,
      kind,
    ]);
    return db.updatedRows > 0;
  }

  /// Hinterlegt den ganzen Schlüsselbund (für [recoveryKey] verschlüsselt)
  /// zur aktuellen Epoche des Haushalts.
  RecoveryStatus storeRecoveryRing(
    String householdId,
    String accountId,
    int epoch,
    String data, [
    int kind = recoveryKind,
  ]) => _transaction(() {
    final key = recoveryKey(accountId, kind);
    if (key == null) return RecoveryStatus.noKey;
    final current =
        db.select('SELECT key_epoch FROM households WHERE id = ?', [
              householdId,
            ]).single['key_epoch']
            as int;
    if (epoch != current) return RecoveryStatus.epochConflict;
    db.execute(
      'INSERT OR REPLACE INTO recovery_rings '
      '(household_id, session_id, epoch, data) VALUES (?, ?, ?, ?)',
      [householdId, key['id'], epoch, data],
    );
    return RecoveryStatus.stored;
  });

  /// Schlüsselbund und spätere Umschläge des Wiederherstellungsschlüssels;
  /// `null` ohne Wiederherstellungsschlüssel.
  ({Map<String, Object?>? ring, List<Row> envelopes})? recoveryEnvelopes(
    String householdId,
    String accountId, [
    int kind = recoveryKind,
  ]) {
    final key = recoveryKey(accountId, kind);
    if (key == null) return null;
    final ring = db.select(
      'SELECT epoch, data FROM recovery_rings '
      'WHERE household_id = ? AND session_id = ?',
      [householdId, key['id']],
    ).firstOrNull;
    return (
      ring: ring == null
          ? null
          : {'epoch': ring['epoch'], 'data': ring['data']},
      envelopes: keyEnvelopes(
        householdId,
        key['id'] as String,
        (ring?['epoch'] as int?) ?? 0,
      ),
    );
  }
}

extension on Accounts {
  /// Ersetzt den Kontoschlüssel (in einer laufenden Transaktion); `null`
  /// entfernt ihn nur.
  void _replaceAccountKey(String accountId, String? publicKey) {
    _dropRecoveryKey(accountId, accountKeyKind);
    if (publicKey != null) _insertKey(accountId, publicKey, accountKeyKind);
  }
}
