part of 'sync_screen.dart';

/// Lizenztext von meinEinkauf (wie LICENSE im Repository).
const ownLicense = '''MIT License

Copyright (c) 2026 LWL3BN

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.''';

/// Version aus dem Build (`version:` in pubspec.yaml), z. B. „1.0.0 (10)“.
String get appVersion {
  const name = String.fromEnvironment('FLUTTER_BUILD_NAME');
  const number = String.fromEnvironment('FLUTTER_BUILD_NUMBER');
  if (name.isEmpty) return 'Entwicklungsversion';
  return number.isEmpty ? name : '$name ($number)';
}

/// „Über meinEinkauf“: Version, eigene Lizenz, Lizenzen der verwendeten
/// Software (Pflicht: die Texte müssen der App beiliegen) – und, wie bei
/// Android, siebenmal auf die Version tippen schaltet die
/// Entwickleroptionen frei.
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key, required this.sync});

  final SyncService sync;

  /// So oft auf die Version tippen.
  static const taps = 7;

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  int _taps = 0;

  void _tapVersion() {
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    void say(String text) => messenger.showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 1)),
    );
    if (SyncService.developerMode.value) {
      say('Die Entwickleroptionen sind schon eingeschaltet.');
      return;
    }
    _taps++;
    final left = AboutScreen.taps - _taps;
    if (left <= 0) {
      _taps = 0;
      widget.sync.setDeveloperMode(true);
      say('Du bist jetzt Entwickler.');
    } else if (left <= 4) {
      say(
        left == 1
            ? 'Noch 1 Schritt, dann bist du Entwickler.'
            : 'Noch $left Schritte, dann bist du Entwickler.',
      );
    }
  }

  void _showOwnLicense() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Lizenz von meinEinkauf'),
      scrollable: true,
      content: const SelectableText(ownLicense),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Schließen'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Frame(
      title: 'Über meinEinkauf',
      children: [
        Card.outlined(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: _divided([
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                leading: const Icon(Icons.info_outline, size: 28),
                title: const Text('Version'),
                subtitle: Text(appVersion),
                onTap: _tapVersion,
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                leading: const Icon(Icons.gavel_outlined, size: 28),
                title: const Text('Lizenz'),
                subtitle: const Text('MIT · © 2026 LWL3BN'),
                onTap: _showOwnLicense,
              ),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => showLicensePage(
              context: context,
              applicationName: 'meinEinkauf',
              applicationVersion: appVersion,
            ),
            child: const Text('Lizenzen der verwendeten Software'),
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: SyncService.developerMode,
          builder: (context, developer, _) {
            if (!developer) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 24, 4, 12),
                  child: Text(
                    'Entwickleroptionen',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                Card.outlined(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      children: _divided([
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          secondary: const Icon(Icons.code),
                          title: const Text('Entwickleroptionen'),
                          subtitle: const Text(
                            'Ausschalten blendet sie wieder aus und schaltet '
                            '„HTTP im Heimnetz“ ab.',
                          ),
                          value: true,
                          onChanged: (_) => widget.sync.setDeveloperMode(false),
                        ),
                        if (!kIsWeb) _LanHttpSwitch(sync: widget.sync),
                      ]),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Entwickleroptionen sichtbar: freigeschaltet – oder „HTTP im Heimnetz“
/// ist noch an (sonst ließe es sich nicht mehr ausschalten).
bool get _showDeveloperOptions =>
    SyncService.developerMode.value || TransportPolicy.lanHttp.value;
