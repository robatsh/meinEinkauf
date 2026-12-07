import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry, kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';

import 'data/database.dart';
import 'platform/system.dart';
import 'sync/sync_service.dart';
import 'ui/lists_screen.dart';
import 'ui/sync_screen.dart' show PasswordResetStart, SyncScreen, ownLicense;

void main() async {
  // Projektlizenz zuerst in „Lizenzen“.
  LicenseRegistry.addLicense(
    () => Stream.value(
      const LicenseEntryWithLineBreaks(['meinEinkauf'], ownLicense),
    ),
  );
  // Im QR-Leser (flutter_zxing) eingebaut, von Flutter nicht erfasst.
  LicenseRegistry.addLicense(() async* {
    for (final (name, file) in const [
      ('zxing-cpp', 'zxing-cpp'),
      ('zint', 'zint'),
      ('stb_image', 'stb'),
    ]) {
      yield LicenseEntryWithLineBreaks([
        name,
      ], await rootBundle.loadString('assets/licenses/$file.txt'));
    }
  });
  WidgetsFlutterBinding.ensureInitialized();
  // Webversion über einen Einladungslink geöffnet (/join#t=…&k=…, vom
  // Server nach /app/ umgeleitet): vor dem Start lesen, bevor das Routing
  // das URL-Fragment ersetzt.
  // Android: von der Webversion über „In der App öffnen“ gestartet.
  final invite = kIsWeb ? _inviteFromUrl(Uri.base) : await _inviteFromSystem();
  final reset = kIsWeb ? _resetFromUrl(Uri.base) : null;
  final accent = await SystemBridge.accentColor();
  final db = AppDatabase();
  final sync = SyncService(db);
  await sync.start();
  runApp(
    EinkaufApp(
      db: db,
      sync: sync,
      initialAccent: accent,
      invite: invite,
      passwordReset: reset,
    ),
  );
}

/// „Passwort vergessen“ aus einem Link: `/app/#reset=<token>` aus der
/// E-Mail oder `/app/#forgot` von der Anmeldung der Serververwaltung.
PasswordResetStart? _resetFromUrl(Uri url) {
  final params = Uri.splitQueryString(url.fragment);
  final token = params['reset'];
  if (token != null && RegExp(r'^[A-Za-z0-9_-]{20,128}$').hasMatch(token)) {
    return (server: Uri.parse(url.origin), token: token);
  }
  if (url.fragment == 'forgot') {
    return (server: Uri.parse(url.origin), token: null);
  }
  return null;
}

InviteLink? _inviteFromUrl(Uri url) {
  final params = Uri.splitQueryString(url.fragment);
  if (params['t'] == null || params['k'] == null) return null;
  return InviteLink.tryParse('${url.origin}/join#${url.fragment}');
}

Future<InviteLink?> _inviteFromSystem() async {
  final link = await SystemBridge.takeLink();
  return link == null ? null : InviteLink.tryParse(link);
}

/// Farbe, wenn das System keine Akzentfarbe liefert.
const _fallbackSeed = Color(0xFFF06445);

class EinkaufApp extends StatefulWidget {
  const EinkaufApp({
    super.key,
    required this.db,
    this.sync,
    this.initialAccent,
    this.invite,
    this.passwordReset,
  });

  final AppDatabase db;

  /// Mit einem Link zum Zurücksetzen des Passworts geöffnet (Webversion).
  final PasswordResetStart? passwordReset;

  /// Abgleich mit dem Haushalt; ohne Angabe ein nicht gestarteter Dienst.
  final SyncService? sync;
  final Color? initialAccent;
  final InviteLink? invite;

  @override
  State<EinkaufApp> createState() => _EinkaufAppState();
}

class _EinkaufAppState extends State<EinkaufApp> with WidgetsBindingObserver {
  late Color? _accent = widget.initialAccent;
  late final SyncService _sync = widget.sync ?? SyncService(widget.db);
  final _navigator = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Farbschema des Systems kann sich ändern, während die App im
  // Hintergrund ist (neues Hintergrundbild, andere Systemfarbe).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    if (state != AppLifecycleState.resumed) return;
    _sync.resume();
    if (!kIsWeb) {
      // Läuft die App schon, kommt eine Einladung beim Zurückkehren an.
      final invite = await _inviteFromSystem();
      if (invite != null) {
        _navigator.currentState?.push(
          MaterialPageRoute<void>(
            builder: (_) => SyncScreen(sync: _sync, invite: invite),
          ),
        );
      }
    }
    final accent = await SystemBridge.accentColor();
    if (mounted && accent != _accent) setState(() => _accent = accent);
  }

  ThemeData _theme(Brightness brightness) {
    return ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: _accent ?? _fallbackSeed,
        brightness: brightness,
        // Dieselbe Variante, mit der Android selbst seine Farben ableitet.
        dynamicSchemeVariant: DynamicSchemeVariant.tonalSpot,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigator,
      title: 'meinEinkauf',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      themeMode: ThemeMode.system,
      locale: const Locale('de'),
      supportedLocales: const [Locale('de')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: ListsScreen(
        db: widget.db,
        sync: _sync,
        invite: widget.invite,
        passwordReset: widget.passwordReset,
      ),
    );
  }
}
