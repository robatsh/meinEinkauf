part of 'sync_screen.dart';

/// Scannt den QR-Code einer Einladung und liefert den Link. Nur in
/// der App; im Browser öffnet die Kamera-App den Link direkt.
Future<InviteLink?> _scanInvite(BuildContext context) =>
    Navigator.push<InviteLink>(
      context,
      MaterialPageRoute(builder: (_) => const _ScanPage()),
    );

class _ScanPage extends StatefulWidget {
  const _ScanPage();

  @override
  State<_ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<_ScanPage> {
  // zxing-cpp statt Google ML Kit: ohne Play-Dienste, quelloffen.
  final _controller = ScannerController(formats: {BarcodeFormat.qrCode});
  var _done = false;
  String? _hint;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _detected(BarcodeCapture capture) {
    if (_done) return;
    for (final code in capture.barcodes) {
      final invite = InviteLink.tryParse(code.text.trim());
      if (invite != null) {
        _done = true;
        Navigator.pop(context, invite);
        return;
      }
      if (_hint == null) {
        setState(
          () => _hint =
              'Das ist kein Einladungs-Code von meinEinkauf. Lass dir die '
              'Einladung in der App zeigen.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('QR-Code scannen')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: BarcodeScanner(
              controller: _controller,
              onDetect: _detected,
              errorBuilder: (context, error) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    error is CameraPermissionException
                        ? 'Ohne Zugriff auf die Kamera geht es nicht. Erlaube '
                              'ihn in den Einstellungen des Handys oder füge '
                              'den Link stattdessen ein.'
                        : 'Die Kamera lässt sich gerade nicht starten. Füge '
                              'den Link stattdessen ein.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge,
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                _hint ??
                    'Halte die Kamera auf den QR-Code, den das andere Handy '
                        'unter „Jemanden einladen“ zeigt.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: _hint == null ? null : theme.colorScheme.error,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
