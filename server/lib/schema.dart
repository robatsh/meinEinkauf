import 'package:sqlite3/sqlite3.dart';

/// Zeitpunkt der Migration in Millisekunden (UTC) als SQL-Ausdruck.
const _nowMs = "CAST(strftime('%s', 'now') AS INTEGER) * 1000";

/// Migrationsschritte. Schritt `i` hebt die Datenbank auf Version `i + 1`.
/// Bestehende Schritte nie ändern, nur neue anhängen.
const migrations = <String>[
  // Version 1: Konten, Sitzungen, Haushalte, Mitgliedschaften.
  '''
  CREATE TABLE IF NOT EXISTS accounts (
    id TEXT PRIMARY KEY NOT NULL,
    email TEXT UNIQUE NOT NULL,
    salt TEXT NOT NULL,
    password_hash TEXT NOT NULL,
    is_admin INTEGER NOT NULL DEFAULT 0
  );
  CREATE TABLE IF NOT EXISTS sessions (
    token_hash TEXT PRIMARY KEY NOT NULL,
    account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    expires_at INTEGER NOT NULL
  );
  CREATE TABLE IF NOT EXISTS households (
    id TEXT PRIMARY KEY NOT NULL,
    name TEXT NOT NULL
  );
  CREATE TABLE IF NOT EXISTS memberships (
    household_id TEXT NOT NULL REFERENCES households(id) ON DELETE CASCADE,
    account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    role TEXT NOT NULL CHECK (role IN ('owner', 'member')),
    PRIMARY KEY (household_id, account_id)
  );
  CREATE INDEX IF NOT EXISTS memberships_account ON memberships(account_id);
  CREATE INDEX IF NOT EXISTS sessions_expires ON sessions(expires_at);
  ''',
  // Version 2: Geräte, Sperren, Einladungen, Synchronisierung.
  // Bestehende Sitzungen werden verworfen.
  '''
  ALTER TABLE accounts ADD COLUMN created_at INTEGER NOT NULL DEFAULT 0;
  ALTER TABLE accounts ADD COLUMN disabled INTEGER NOT NULL DEFAULT 0;
  UPDATE accounts SET created_at = $_nowMs;

  DROP TABLE sessions;
  CREATE TABLE sessions (
    token_hash TEXT PRIMARY KEY NOT NULL,
    id TEXT UNIQUE NOT NULL,
    account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    device_name TEXT,
    created_at INTEGER NOT NULL,
    last_seen_at INTEGER NOT NULL,
    expires_at INTEGER
  );
  CREATE INDEX sessions_account ON sessions(account_id);
  CREATE INDEX sessions_expires ON sessions(expires_at);

  ALTER TABLE households ADD COLUMN created_at INTEGER NOT NULL DEFAULT 0;
  ALTER TABLE households ADD COLUMN seq INTEGER NOT NULL DEFAULT 0;
  UPDATE households SET created_at = $_nowMs;

  ALTER TABLE memberships ADD COLUMN created_at INTEGER NOT NULL DEFAULT 0;
  UPDATE memberships SET created_at = $_nowMs;

  CREATE TABLE invitations (
    token_hash TEXT PRIMARY KEY NOT NULL,
    household_id TEXT NOT NULL REFERENCES households(id) ON DELETE CASCADE,
    created_by TEXT REFERENCES accounts(id) ON DELETE SET NULL,
    expires_at INTEGER NOT NULL,
    used_at INTEGER,
    used_by TEXT REFERENCES accounts(id) ON DELETE SET NULL
  );
  CREATE INDEX invitations_household ON invitations(household_id);

  CREATE TABLE sync_records (
    household_id TEXT NOT NULL REFERENCES households(id) ON DELETE CASCADE,
    entity TEXT NOT NULL,
    record_id TEXT NOT NULL,
    field TEXT NOT NULL,
    hlc TEXT NOT NULL,
    data TEXT NOT NULL,
    seq INTEGER NOT NULL,
    PRIMARY KEY (household_id, entity, record_id, field)
  );
  CREATE INDEX sync_records_seq ON sync_records(household_id, seq);
  ''',
  // Version 3: Geräteschlüssel, Schlüsselwechsel, Aufräumen.
  '''
  ALTER TABLE sessions ADD COLUMN public_key TEXT;

  ALTER TABLE households ADD COLUMN key_epoch INTEGER NOT NULL DEFAULT 1;
  ALTER TABLE households ADD COLUMN rotation_needed INTEGER NOT NULL DEFAULT 0;
  ALTER TABLE households ADD COLUMN purge_seq INTEGER NOT NULL DEFAULT 0;

  ALTER TABLE invitations ADD COLUMN keyring TEXT;

  CREATE TABLE key_envelopes (
    household_id TEXT NOT NULL REFERENCES households(id) ON DELETE CASCADE,
    epoch INTEGER NOT NULL,
    session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
    data TEXT NOT NULL,
    PRIMARY KEY (household_id, epoch, session_id)
  );
  CREATE INDEX key_envelopes_session ON key_envelopes(session_id);
  ''',
  // Version 4: Einladungen im Moment des Widerrufs entwerten.
  '''
  DELETE FROM invitations WHERE used_at IS NULL AND household_id IN
    (SELECT id FROM households WHERE rotation_needed = 1);
  CREATE TRIGGER invalidate_invitations_on_rotation
    AFTER UPDATE OF rotation_needed ON households WHEN NEW.rotation_needed = 1
    BEGIN
      DELETE FROM invitations WHERE household_id = NEW.id AND used_at IS NULL;
    END;
  ''',
  // Version 5: API-Keys für externe Apps und Briefkasten.
  '''
  CREATE TABLE api_keys (
    id TEXT PRIMARY KEY NOT NULL,
    household_id TEXT NOT NULL REFERENCES households(id) ON DELETE CASCADE,
    list_id TEXT NOT NULL,
    name TEXT NOT NULL,
    token_hash TEXT UNIQUE NOT NULL,
    token_hint TEXT NOT NULL,
    created_by TEXT REFERENCES accounts(id) ON DELETE SET NULL,
    created_at INTEGER NOT NULL,
    expires_at INTEGER,
    paused INTEGER NOT NULL DEFAULT 0,
    feedback INTEGER NOT NULL DEFAULT 0,
    daily_limit INTEGER NOT NULL,
    last_used_at INTEGER
  );
  CREATE INDEX api_keys_household ON api_keys(household_id);

  CREATE TABLE api_items (
    id TEXT PRIMARY KEY NOT NULL,
    key_id TEXT NOT NULL REFERENCES api_keys(id) ON DELETE CASCADE,
    household_id TEXT NOT NULL REFERENCES households(id) ON DELETE CASCADE,
    idempotency_key TEXT,
    created_at INTEGER NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending',
    status_at INTEGER,
    UNIQUE (key_id, idempotency_key)
  );
  CREATE INDEX api_items_key ON api_items(key_id, created_at);
  CREATE INDEX api_items_created ON api_items(created_at);

  CREATE TABLE api_envelopes (
    item_id TEXT NOT NULL REFERENCES api_items(id) ON DELETE CASCADE,
    session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
    household_id TEXT NOT NULL REFERENCES households(id) ON DELETE CASCADE,
    data TEXT NOT NULL,
    PRIMARY KEY (item_id, session_id)
  );
  CREATE INDEX api_envelopes_session ON api_envelopes(household_id, session_id);
  ''',
  // Version 6: Reihenfolge der Gerätemeldungen getrennt von der Serverzeit.
  // `status_at` ist Serverzeit (Anzeige, Statistik), `reported_at` die
  // Gerätezeit der letzten Meldung. Sonst verwirft ein vorgehender Server
  // die Meldung „gekauft“ nach seiner eigenen Quittung.
  '''
  ALTER TABLE api_items ADD COLUMN reported_at INTEGER;
  ''',
  // Version 7: Einstellungen aus dem Adminbereich, E-Mail-Bestätigung,
  // Passwort-Reset per Code oder Link, letzte Aktivität fürs Aufräumen.
  // Bestehende Konten gelten als bestätigt.
  '''
  CREATE TABLE settings (
    key TEXT PRIMARY KEY NOT NULL,
    value TEXT NOT NULL
  );
  ALTER TABLE accounts ADD COLUMN email_verified_at INTEGER;
  UPDATE accounts SET email_verified_at = created_at;
  ALTER TABLE accounts ADD COLUMN last_active_at INTEGER NOT NULL DEFAULT 0;
  UPDATE accounts SET last_active_at = MAX(created_at, COALESCE(
    (SELECT MAX(last_seen_at) FROM sessions s WHERE s.account_id = accounts.id),
    0));
  CREATE TABLE email_codes (
    account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    purpose TEXT NOT NULL CHECK (purpose IN ('reset', 'verify')),
    code_hash TEXT NOT NULL,
    token_hash TEXT,
    expires_at INTEGER NOT NULL,
    attempts INTEGER NOT NULL DEFAULT 0,
    sent_at INTEGER NOT NULL,
    PRIMARY KEY (account_id, purpose)
  );
  CREATE INDEX email_codes_token ON email_codes(token_hash);
  ''',
  // Version 8: Schlüsselepoche der Einladung. Ein abgebrochener Beitritt
  // darf dieselbe Einladung noch einmal einlösen, solange ihr
  // Schlüsselbund aktuell ist.
  '''
  ALTER TABLE invitations ADD COLUMN epoch INTEGER;
  ''',
  // Version 9: Anmeldesperre (falsche Passwörter je E-Mail und IP, höchstens
  // 24 Stunden) und Sicherheitsprotokoll für die Verwaltung (90 Tage).
  '''
  CREATE TABLE login_failures (
    email TEXT NOT NULL,
    ip TEXT NOT NULL,
    at INTEGER NOT NULL
  );
  CREATE INDEX login_failures_email ON login_failures(email, at);
  CREATE TABLE security_events (
    at INTEGER NOT NULL,
    kind TEXT NOT NULL,
    detail TEXT NOT NULL
  );
  CREATE INDEX security_events_at ON security_events(at);
  ''',
  // Version 10: Wiederherstellungsschlüssel. Eine Sitzung ohne nutzbares
  // Token, deren öffentlicher Schlüssel wie ein Gerät Umschläge bekommt;
  // dazu je Haushalt der ganze Schlüsselbund (auch ältere Epochen).
  '''
  ALTER TABLE sessions ADD COLUMN recovery INTEGER NOT NULL DEFAULT 0;
  CREATE TABLE recovery_rings (
    household_id TEXT NOT NULL REFERENCES households(id) ON DELETE CASCADE,
    session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
    epoch INTEGER NOT NULL,
    data TEXT NOT NULL,
    PRIMARY KEY (household_id, session_id)
  );
  CREATE INDEX recovery_rings_session ON recovery_rings(session_id);
  ''',
  // Version 11: Anmeldung wie bei Bitwarden. Die App leitet aus E-Mail und
  // Passwort einen Anmeldenachweis ab; gespeichert wird dessen Hash
  // (kdf = 1). Ältere Konten (kdf = 0) stellt die nächste Anmeldung mit
  // dem Passwort um. Der Kontoschlüssel ist eine Sitzung mit recovery = 2.
  '''
  ALTER TABLE accounts ADD COLUMN kdf INTEGER NOT NULL DEFAULT 0;
  ''',
  // Version 12: optionale Zwei-Faktor-Anmeldung (Authenticator-App oder
  // Code per E-Mail) mit einmaligen Wiederherstellungscodes.
  '''
  ALTER TABLE accounts ADD COLUMN two_factor TEXT
    CHECK (two_factor IN ('totp', 'email'));
  ALTER TABLE accounts ADD COLUMN totp_secret TEXT;
  ALTER TABLE accounts ADD COLUMN totp_pending TEXT;
  ALTER TABLE accounts ADD COLUMN totp_last_step INTEGER NOT NULL DEFAULT 0;
  CREATE TABLE backup_codes (
    account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    code_hash TEXT NOT NULL,
    PRIMARY KEY (account_id, code_hash)
  );
  CREATE TABLE login_codes (
    account_id TEXT PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
    code_hash TEXT NOT NULL,
    expires_at INTEGER NOT NULL,
    attempts INTEGER NOT NULL DEFAULT 0,
    sent_at INTEGER NOT NULL
  );
  ''',
  // Version 13: Registrierung und Beitritt gehören zusammen. Eine
  // begonnene Authenticator-Einrichtung gilt nur in derselben Sitzung.
  '''
  ALTER TABLE invitations ADD COLUMN registered_by TEXT
    REFERENCES accounts(id) ON DELETE CASCADE;
  ALTER TABLE accounts ADD COLUMN totp_pending_session TEXT;
  ALTER TABLE accounts ADD COLUMN totp_pending_until INTEGER;
  UPDATE accounts SET totp_pending = NULL;
  ''',
];

/// Aktuelle Schemaversion.
int get schemaVersion => migrations.length;

int userVersion(Database db) =>
    db.select('PRAGMA user_version').single.values.first as int;

/// Hebt die Datenbank auf [schemaVersion]; jeder Schritt in einer Transaktion.
void migrate(Database db) {
  var version = userVersion(db);
  if (version == 0 &&
      db
          .select(
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'accounts'",
          )
          .isNotEmpty) {
    // Datenbank aus der Zeit vor den Migrationen: heutiges Schema 1.
    version = 1;
  }
  if (version > schemaVersion) {
    throw StateError(
      'Die Datenbank stammt von einer neueren Serverversion (Schema $version).',
    );
  }
  for (; version < schemaVersion; version++) {
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute(migrations[version]);
      db.execute('PRAGMA user_version = ${version + 1}');
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }
}
