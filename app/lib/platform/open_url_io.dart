import 'system.dart';

Future<void> openUrl(Uri url) => SystemBridge.openUrl(url);

/// Nur in der Webversion nötig.
Future<void> openInApp(String address) async {}
