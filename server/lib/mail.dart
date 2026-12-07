import 'dart:io' show HandshakeException;

import 'package:mailer/mailer.dart' as mailer;
import 'package:mailer/smtp_server.dart' as mailer;

/// Verschlüsselung der SMTP-Verbindung.
enum SmtpSecurity {
  /// Direkt per TLS (meist Port 465).
  ssl,

  /// Unverschlüsselt verbinden, dann per STARTTLS absichern (meist 587).
  /// Ohne STARTTLS bricht der Versand ab.
  starttls,

  /// Ohne Verschlüsselung (nur für einen Mailserver im eigenen Netz).
  none;

  static SmtpSecurity parse(String? value) =>
      values.where((s) => s.name == value).firstOrNull ?? starttls;
}

/// Zugangsdaten zum Mailserver aus dem Adminbereich.
class SmtpSettings {
  const SmtpSettings({
    required this.host,
    required this.port,
    required this.security,
    required this.from,
    this.username,
    this.password,
    this.fromName = 'meinEinkauf',
  });

  final String host;
  final int port;
  final SmtpSecurity security;
  final String from;
  final String fromName;
  final String? username;
  final String? password;
}

/// Eine E-Mail als reiner Text.
class Mail {
  const Mail({required this.to, required this.subject, required this.text});

  final String to;
  final String subject;
  final String text;
}

/// Versendet E-Mails; in Tests durch eine Attrappe ersetzt.
abstract interface class Mailer {
  /// Wirft [MailException], wenn der Versand scheitert.
  Future<void> send(SmtpSettings settings, Mail mail);
}

class MailException implements Exception {
  const MailException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Versand per SMTP (Paket `mailer`).
class SmtpMailer implements Mailer {
  const SmtpMailer();

  @override
  Future<void> send(SmtpSettings settings, Mail mail) async {
    final server = mailer.SmtpServer(
      settings.host,
      port: settings.port,
      ssl: settings.security == SmtpSecurity.ssl,
      allowInsecure: settings.security == SmtpSecurity.none,
      username: settings.username?.isEmpty ?? true ? null : settings.username,
      password: settings.password?.isEmpty ?? true ? null : settings.password,
    );
    final message = mailer.Message()
      ..from = mailer.Address(settings.from, settings.fromName)
      ..recipients.add(mail.to)
      ..subject = mail.subject
      ..text = mail.text;
    try {
      await mailer.send(message, server, timeout: const Duration(seconds: 20));
    } on mailer.SmtpClientAuthenticationException {
      throw const MailException(
        'Anmeldung am Mailserver fehlgeschlagen (Benutzer oder Passwort).',
      );
    } on mailer.SmtpUnsecureException {
      throw const MailException(
        'Der Mailserver bietet kein STARTTLS an. Wähle „SSL/TLS“ oder – nur '
        'im eigenen Netz – „ohne Verschlüsselung“.',
      );
    } on mailer.MailerException catch (error) {
      final problems = error.problems.map((p) => p.msg).join('; ');
      throw MailException(
        'Mailserver meldet: ${problems.isEmpty ? error.message : problems}',
      );
    } on HandshakeException catch (error) {
      throw MailException(
        'Das Zertifikat des Mailservers ließ sich nicht prüfen. Stimmt der '
        'Servername (er muss zum Zertifikat passen, keine IP-Adresse)? '
        'Fehlen auf dem Server die Stammzertifikate (Paket '
        'ca-certificates)? Details: ${error.osError?.message ?? error.message}',
      );
    } on Exception catch (error) {
      throw MailException('Mailserver nicht erreichbar: $error');
    }
  }
}
