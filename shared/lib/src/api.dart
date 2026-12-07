/// API für externe Apps (API-Keys und Briefkasten), Version 1.
///
/// Ein Haushaltsverwalter erstellt für genau eine Liste einen API-Key. Eine
/// fremde App braucht nur Serveradresse und Key:
///
///     GET  /api/ext/v1/key            -> Name, Ablauf, Rückmeldung, Limit
///     POST /api/ext/v1/items          {name, quantity?, unit?, from?,
///                                      idempotency_key?} -> {id, status}
///     GET  /api/ext/v1/items/{id}     -> {id, status, status_at?}
///
/// Der Server verschlüsselt jeden Artikel sofort für die Geräte des
/// Haushalts ([ItemSeal]) und speichert nur diese Umschläge. Ein Gerät holt
/// sie ab, setzt die Artikel als normale verschlüsselte Einträge auf die
/// Liste und quittiert:
///
///     GET  /api/v1/households/{id}/api-inbox        -> {items: [...]}
///     POST /api/v1/households/{id}/api-inbox/ack    {ids: [...]}
///     POST /api/v1/households/{id}/api-status       {items: [{id, status, at}]}
///
/// Verwaltung (nur Verwalter dürfen ändern, alle Mitglieder lesen):
///
///     GET    /api/v1/households/{id}/api-keys
///     POST   /api/v1/households/{id}/api-keys       -> Key einmal im Klartext
///     PATCH  /api/v1/households/{id}/api-keys/{key}
///     DELETE /api/v1/households/{id}/api-keys/{key}
///     GET    /api/v1/households/{id}/api-keys/{key}/stats
abstract final class ApiProtocol {
  static const version = 1;

  /// Präfix der Keys; erkennbar in Logs und bei Secret-Scannern.
  static const tokenPrefix = 'mek_';
  static final _token = RegExp(r'^mek_[A-Za-z0-9_-]{43}$');

  static bool isToken(String? value) =>
      value != null && _token.hasMatch(value);

  static const maxName = 200;
  static const maxFrom = 60;
  static const maxUnit = 16;
  static const maxKeyName = 60;
  static const maxIdempotencyKey = 128;
  static const maxQuantity = 1000000;

  static const defaultDailyLimit = 200;
  static const maxDailyLimit = 10000;

  /// So lange bleiben Status und Tagesstatistik erhalten.
  static const retention = Duration(days: 90);

  /// Status eines Artikels.
  static const statusPending = 'pending'; // wartet auf ein Gerät
  static const statusOpen = 'open'; // steht auf der Liste
  static const statusBought = 'bought'; // abgehakt
  static const statusDeleted = 'deleted'; // gelöscht, ohne Kauf

  /// Was eine fremde App ohne erlaubte Rückmeldung sieht.
  static const statusAccepted = 'accepted';

  /// Status, die Geräte melden dürfen.
  static const reportable = {statusOpen, statusBought, statusDeleted};

  /// Fehlercodes (Feld `code`).
  static const codeInvalidKey = 'invalid_key';
  static const codePaused = 'paused';
  static const codeDailyLimit = 'daily_limit';
  static const codeNoDevice = 'no_device';
}

/// Inhalt eines Artikel-Umschlags. Nur Geräte des Haushalts lesen ihn.
class ApiItem {
  const ApiItem({
    required this.id,
    required this.keyId,
    required this.listId,
    required this.name,
    required this.createdAt,
    this.quantity,
    this.unit,
    this.from,
  });

  /// ID beim Server; die App übernimmt sie als Artikel-ID, damit eine
  /// doppelte Abholung keinen zweiten Eintrag erzeugt.
  final String id;
  final String keyId;
  final String listId;
  final String name;
  final double? quantity;

  /// Einheitencode aus dem Katalog der App; unbekannte Codes ignoriert sie.
  final String? unit;

  /// Wer den Artikel wünscht (Feld `from` oder Name des Keys).
  final String? from;
  final DateTime createdAt;

  Map<String, Object?> toJson() => {
    'v': 1,
    'id': id,
    'key_id': keyId,
    'list_id': listId,
    'name': name,
    if (quantity != null) 'quantity': quantity,
    if (unit != null) 'unit': unit,
    if (from != null) 'from': from,
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  static ApiItem fromJson(Object? json) {
    if (json is! Map || json['v'] != 1) {
      throw const FormatException('Artikel-Umschlag ungültig');
    }
    String text(String field) {
      final value = json[field];
      if (value is! String || value.isEmpty) {
        throw FormatException('Feld $field fehlt');
      }
      return value;
    }

    final quantity = json['quantity'];
    final unit = json['unit'];
    final from = json['from'];
    return ApiItem(
      id: text('id'),
      keyId: text('key_id'),
      listId: text('list_id'),
      name: text('name'),
      quantity: quantity is num ? quantity.toDouble() : null,
      unit: unit is String ? unit : null,
      from: from is String ? from : null,
      createdAt: DateTime.parse(text('created_at')).toUtc(),
    );
  }
}
