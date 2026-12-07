import 'open_url_io.dart'
    if (dart.library.js_interop) 'open_url_web.dart'
    as impl;

/// Öffnet [url] (nur http/https) im Browser des Systems bzw. in einem
/// neuen Tab der Webversion. Ohne Plugin.
Future<void> openUrl(Uri url) async {
  if (url.scheme != 'https' && url.scheme != 'http') return;
  await impl.openUrl(url);
}

/// Webversion: öffnet die installierte App mit [address] (`intent://…`).
Future<void> openInApp(String address) => impl.openInApp(address);
