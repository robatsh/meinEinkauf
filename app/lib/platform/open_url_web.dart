import 'dart:js_interop';

@JS('window.open')
external JSAny? _open(String url, String target);

Future<void> openUrl(Uri url) async {
  _open(url.toString(), '_blank');
}

@JS('location')
external _Location get _location;

extension type _Location(JSObject _) implements JSObject {
  external set href(String value);
}

/// Wechselt zur installierten App (`intent://…` in Chrome auf Android).
Future<void> openInApp(String address) async {
  _location.href = address;
}
