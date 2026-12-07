import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mein_einkauf_shared/mein_einkauf_shared.dart';
import 'package:flutter_zxing/scanner.dart'
    show
        BarcodeCapture,
        BarcodeFormat,
        BarcodeScanner,
        CameraPermissionException,
        ScannerController;
import 'package:qr/qr.dart' as qr;
import 'package:qr/qr.dart' show QrImage;

import '../platform/open_url.dart';
import '../sync/server_api.dart';
import '../sync/sync_service.dart';
import 'dialogs.dart';

part 'sync_about.dart';
part 'sync_api_keys.dart';
part 'sync_setup.dart';
part 'sync_two_factor.dart';
part 'sync_household.dart';
part 'sync_password.dart';
part 'sync_profile.dart';
part 'sync_recovery.dart';
part 'sync_scan.dart';
part 'sync_widgets.dart';

Future<void> openSyncScreen(
  BuildContext context,
  SyncService sync, {
  InviteLink? invite,
}) {
  return Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => SyncScreen(sync: sync, invite: invite),
    ),
  );
}

/// Gemeinsam einkaufen: geführte Einrichtung, solange das Gerät mit keinem
/// Haushalt verbunden ist (oder mit einer Einladung geöffnet wurde); danach
/// das Profil.
class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key, required this.sync, this.invite});

  final SyncService sync;
  final InviteLink? invite;

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  /// Die Einrichtung bleibt bis zur „Geschafft“-Seite sichtbar, auch wenn
  /// das Gerät schon verbunden ist.
  late bool _setup =
      widget.invite != null || widget.sync.households.value.isEmpty;

  @override
  void initState() {
    super.initState();
    widget.sync.households.addListener(_householdsChanged);
  }

  @override
  void dispose() {
    widget.sync.households.removeListener(_householdsChanged);
    super.dispose();
  }

  void _householdsChanged() {
    if (widget.sync.households.value.isEmpty && !_setup) {
      setState(() => _setup = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<HouseholdSync>>(
      valueListenable: widget.sync.households,
      builder: (context, households, _) {
        if (_setup || households.isEmpty) {
          return _SetupFlow(
            sync: widget.sync,
            invite: widget.invite,
            onFinished: () => setState(() => _setup = false),
          );
        }
        return ProfileScreen(sync: widget.sync);
      },
    );
  }
}
