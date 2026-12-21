/// Konto-Vertrag zwischen App und Server: Registrierung, E-Mail-Bestätigung
/// und Passwort-Reset.
abstract final class AccountProtocol {
  /// Einzelne Postfachadresse ohne Anzeigenamen oder Adressliste.
  static final _mailbox = RegExp(
    r'^[^\s@\x00-\x1f\x7f-\x9f<>,:;"\\()\[\]]+@[a-zA-Z0-9\u0080-\uFFFF-]+'
    r'(?:\.[a-zA-Z0-9\u0080-\uFFFF-]+)+$',
  );
  static final _control = RegExp(
    r'[\x00-\x1f\x7f-\x9f\u2028\u2029\u202a-\u202e\u2066-\u2069]',
  );

  static bool isSingleLine(String value) => !_control.hasMatch(value);

  static bool isEmail(String value) {
    if (value.length > 254 ||
        !isSingleLine(value) ||
        !_mailbox.hasMatch(value) ||
        value.contains(RegExp(r'\s')))
      return false;
    final parts = value.split('@');
    final local = parts.first;
    return !local.startsWith('.') &&
        !local.endsWith('.') &&
        !local.contains('..') &&
        parts.last
            .split('.')
            .every(
              (label) =>
                  label.length <= 63 &&
                  !label.startsWith('-') &&
                  !label.endsWith('-'),
            );
  }

  /// Registrierungsmodi in `GET /api/v1/server-info`.
  static const registrationOpen = 'open';
  static const registrationRestricted = 'restricted';
  static const registrationClosed = 'closed';

  /// Länge der Codes, die per E-Mail kommen.
  static const codeLength = 6;

  /// Fehlercodes (Feld `code` in Fehlerantworten).
  static const codeRegistrationClosed = 'registration_closed';
  static const codeRegistrationRestricted = 'registration_restricted';
  static const codeEmailUnverified = 'email_unverified';
  static const codeInvalidCode = 'invalid_code';
  static const codeExpiredCode = 'expired_code';
  static const codeMailUnavailable = 'mail_unavailable';

  /// Anmeldung nach zu vielen falschen Passwörtern vorübergehend gesperrt.
  static const codeLoginLocked = 'login_locked';

  /// Konto hat noch einen Passwort-Hash aus der Zeit vor [AccountSecret]:
  /// einmal mit dem Passwort selbst anmelden, der Server stellt dabei um.
  static const codePasswordUpgrade = 'password_upgrade';

  /// Felder für den Anmeldenachweis und den öffentlichen Kontoschlüssel
  /// (statt `password`, siehe [AccountSecret]).
  static const fieldAuth = 'auth';

  /// Zweiter Faktor: Feld für den Code (Authenticator-App, E-Mail oder
  /// Wiederherstellungscode) und Fehlercodes, wenn er fehlt oder falsch ist.
  static const fieldOtp = 'otp';
  static const codeSecondFactorTotp = 'second_factor_totp';
  static const codeSecondFactorEmail = 'second_factor_email';
  static const codeSecondFactorInvalid = 'second_factor_invalid';
  static const fieldAccountKey = 'account_key';
}
