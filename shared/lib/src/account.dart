/// Konto-Vertrag zwischen App und Server: Registrierung, E-Mail-Bestätigung
/// und Passwort-Reset.
abstract final class AccountProtocol {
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
