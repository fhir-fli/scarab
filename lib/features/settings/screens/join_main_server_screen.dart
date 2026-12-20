import 'dart:io';

import 'package:fhirant_server/fhirant_server.dart'
    show DeviceInvitation, DeviceJoinFailure;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/auth/screens/person_code_screens.dart';
import 'package:scarab/features/auth/screens/verify_screen.dart';
import 'package:scarab/l10n/l10n.dart';

/// Joins this phone to the main server by scanning the code its
/// Administration, Apps, Add a phone shows (SCREEN-JOIN section 4; the
/// the-tinkering join-v2, accepted 2026-12-14).
///
/// The camera is asked for in context, after saying why (Android's
/// guidance, SCREEN-JOIN section 3); refused, it says so with no settings
/// link, and Ask again is offered once, because after two refusals Android
/// no longer asks. Codes that are not a main server's are ignored while
/// scanning. Each answer's message shows with the camera still on, so the
/// next code can be scanned at once. While joining there is no way back:
/// the request cannot be called back.
class JoinMainServerScreen extends ConsumerStatefulWidget {
  const JoinMainServerScreen({super.key});

  @override
  ConsumerState<JoinMainServerScreen> createState() => _JoinState();
}

enum _Step { why, scanning, refused, joining, joined }

class _JoinState extends ConsumerState<JoinMainServerScreen> {
  _Step _step = _Step.why;
  int _asks = 0;
  late String _address;
  String? _error;

  void _ask() => setState(() {
    _asks++;
    _error = null;
    _step = _Step.scanning;
  });

  void _refused() {
    if (mounted && _step == _Step.scanning) {
      setState(() => _step = _Step.refused);
    }
  }

  Future<void> _scanned(String text) async {
    if (_step != _Step.scanning) return;
    final invitation = DeviceInvitation.tryParse(text);
    // Another code: the camera may pass over it on the way.
    if (invitation == null) return;
    setState(() {
      _step = _Step.joining;
      _address = invitation.mainServer;
      _error = null;
    });
    final l10n = context.l10n;
    String? error;
    final ctl = ref.read(sessionProvider.notifier);
    try {
      final done = await verifyItsYou(
        context,
        reason: l10n.verifyToJoin,
        action: (confirm) =>
            ctl.joinMainServer(invitation, confirmPin: confirm),
      );
      // Closed, or the phone's prompt cancelled: back to before the
      // camera, so the code still in view does not open it again.
      if (!done) {
        if (mounted) setState(() => _step = _Step.why);
        return;
      }
    } on DeviceJoinFailure catch (e) {
      error = switch (e.status) {
        401 => l10n.joinUsed,
        400 => l10n.joinTaken,
        _ => l10n.joinRefused(e.status),
      };
    } on HandshakeException catch (e) {
      // The pinned client refuses a certificate other than the code's:
      // BoringSSL's CERTIFICATE_VERIFY_FAILED. A connection closed during
      // the handshake (a port that is not the main server, or plain http
      // there) is a HandshakeException too, and is not the certificate
      // (measured, review of #27). The exception has no code for it, only
      // its text.
      error = '$e'.contains('CERTIFICATE_VERIFY_FAILED')
          ? l10n.joinCertificate
          : l10n.joinUnreachable(invitation.mainServer);
    } on SocketException {
      error = l10n.joinUnreachable(invitation.mainServer);
    } on http.ClientException {
      // Closed mid-answer, or called off at the deadline (package:http
      // turns HttpException into ClientException).
      error = l10n.joinUnreachable(invitation.mainServer);
    } on Object {
      // Anything else the join throws, Errors included (before fhirant
      // #176 an unexpected refusal body threw a TypeError; review of #27):
      // still a way out, never "Joining..." for ever. What it was is in the
      // log entry the session wrote, except a refusal before the join
      // starts (not allowed, or a join already under way), which is not
      // logged; this screen brings about neither.
      error = l10n.joinUnreachable(invitation.mainServer);
    }
    if (!mounted) return;
    setState(() {
      _error = error;
      _step = error == null ? _Step.joined : _Step.scanning;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final joining = _step == _Step.joining;
    final scanner = ref.watch(codeScannerProvider);
    final where = Text(l10n.joinWhere);
    final Widget words;
    Widget? camera;
    switch (_step) {
      case _Step.why:
        words = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            where,
            const SizedBox(height: 16),
            _Info(l10n.joinCameraWhy),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.joinCancel),
                ),
                FilledButton(
                  key: const ValueKey('join-continue'),
                  onPressed: _ask,
                  child: Text(l10n.joinContinue),
                ),
              ],
            ),
          ],
        );
      case _Step.refused:
        words = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Problem(l10n.joinCameraRefused),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.joinBack),
                ),
                if (_asks < 2)
                  FilledButton(
                    key: const ValueKey('join-ask-again'),
                    onPressed: _ask,
                    child: Text(l10n.joinAskAgain),
                  ),
              ],
            ),
          ],
        );
      case _Step.joining:
        words = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(l10n.joinJoining(_address)),
            ),
            const SizedBox(height: 16),
            const Center(child: CircularProgressIndicator()),
          ],
        );
      case _Step.joined:
        words = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(l10n.joinJoined(_address)),
            ),
            const SizedBox(height: 24),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton(
                key: const ValueKey('join-done'),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.joinDone),
              ),
            ),
          ],
        );
      case _Step.scanning:
        words = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            where,
            if (_error != null) ...[
              const SizedBox(height: 16),
              _Problem(_error!),
            ],
          ],
        );
        camera = Column(
          children: [
            LayoutBuilder(
              builder: (context, box) {
                // At most half the screen's height: a turned phone keeps
                // the view in sight (join-v1).
                final side = [
                  box.maxWidth,
                  MediaQuery.sizeOf(context).height / 2,
                ].reduce((a, b) => a < b ? a : b);
                return SizedBox.square(
                  dimension: side,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: scanner(_scanned, onRefused: _refused),
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            Text(l10n.joinCameraReads, textAlign: TextAlign.center),
          ],
        );
    }
    // Side by side where both fit at the text size in use: 600 px at
    // normal text (join-v1).
    final across =
        camera != null &&
        MediaQuery.sizeOf(context).width >=
            MediaQuery.textScalerOf(context).scale(600);
    return PopScope(
      canPop: !joining,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !joining,
          title: Text(l10n.joinTitle),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: across ? 880 : 420),
                child: across
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: words),
                          const SizedBox(width: 24),
                          Expanded(child: camera),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          words,
                          if (camera != null) ...[
                            const SizedBox(height: 16),
                            camera,
                          ],
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A note on a tinted card (join-v2 `.info`).
class _Info extends StatelessWidget {
  const _Info(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Card.filled(
    margin: EdgeInsets.zero,
    child: Padding(padding: const EdgeInsets.all(16), child: Text(text)),
  );
}

/// What went wrong, read out when it appears (join-v2 `.errbox`,
/// `role="alert"`).
class _Problem extends StatelessWidget {
  const _Problem(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Card.filled(
        margin: EdgeInsets.zero,
        color: scheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            text,
            key: const ValueKey('join-problem'),
            style: TextStyle(color: scheme.onErrorContainer),
          ),
        ),
      ),
    );
  }
}
