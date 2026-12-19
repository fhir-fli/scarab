import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/sync/network.dart';
import 'package:scarab/core/sync/records_sync.dart';
import 'package:scarab/l10n/l10n.dart';

/// Lock, from the account menu (Grey 2026-12-18): with none of the
/// signed-in person's changes waiting, it locks at once; otherwise it asks
/// first, in the words of Miami screens' Lock dialog (2026-12-18): "Send,
/// then lock" while the phone has a network, "Lock now" always. The idle
/// limit and the app going out of sight lock without asking
/// ([SessionController.lock]). Lock always locks: if what is waiting
/// cannot be read, it locks at once.
Future<void> lockAsking(BuildContext context, WidgetRef ref) async {
  final session = ref.read(sessionProvider.notifier);
  int count;
  SendReach reach;
  try {
    count = await session.changesToSendBeforeLock();
    reach = count == 0 ? SendReach.connected : await session.reachBeforeLock();
  } on Object catch (e, s) {
    FlutterError.reportError(
      FlutterErrorDetails(exception: e, stack: s, library: 'scarab lock'),
    );
    count = 0;
    reach = SendReach.connected;
  }
  if (count == 0 || !context.mounted) {
    await session.lock();
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (_) => LockDialog(count: count, reach: reach),
  );
}

/// Lock's question when changes are waiting: asking, sending, or not sent.
class LockDialog extends ConsumerStatefulWidget {
  const LockDialog({required this.count, required this.reach, super.key})
    : step = LockStep.ask,
      why = LockWhy.notTaken,
      left = count;

  /// At [step], as a test lays out each step in each language.
  @visibleForTesting
  const LockDialog.at({
    required this.count,
    required this.reach,
    required this.step,
    this.why = LockWhy.notTaken,
    int? left,
    super.key,
  }) : left = left ?? count;

  /// How many of the signed-in person's changes could still go.
  final int count;

  /// Whether they can be sent now.
  final SendReach reach;

  /// The step it opens at, why, and how many were left.
  final LockStep step;
  final LockWhy why;
  final int left;

  @override
  ConsumerState<LockDialog> createState() => _LockDialogState();
}

/// The steps of Lock's question.
enum LockStep { ask, sending, failed }

/// Why they were not sent (Miami screens, 2026-12-18).
enum LockWhy { refused, noNetwork, notAnswering, notApproved, notTaken }

class _LockDialogState extends ConsumerState<LockDialog> {
  late LockStep _step = widget.step;

  /// How many could still go when the last send began, and how many after.
  late int _sending = widget.count;
  late int _left = widget.left;
  late LockWhy _why = widget.why;

  SessionController get _session => ref.read(sessionProvider.notifier);

  Future<void> _lockNow() async {
    Navigator.pop(context);
    await _session.lock();
  }

  Future<void> _send() async {
    setState(() {
      _sending = _left;
      _step = LockStep.sending;
    });
    ({int left, bool refused, SyncStatus status})? result;
    LockWhy why;
    try {
      result = await _session.sendThenLock();
      if (result == null) {
        // Locked: the sign-in screen is the confirmation.
        if (mounted) Navigator.pop(context);
        return;
      }
      why = await _reason(result.refused, result.status);
    } on Object catch (e, s) {
      // What is waiting could not be read: the log keeps why.
      FlutterError.reportError(
        FlutterErrorDetails(exception: e, stack: s, library: 'scarab lock'),
      );
      why = LockWhy.notTaken;
    }
    if (!mounted) return;
    setState(() {
      _left = result?.left ?? _sending;
      _why = why;
      _step = LockStep.failed;
    });
  }

  /// Why they were not sent, in the Sync page's words (Miami screens,
  /// 2026-12-18): one of the person's changes refused by this send, no
  /// network, the main server not answering, the person not yet approved
  /// there (fhirant's reason code, fhirant #187), or else not taken.
  /// fhirant's own text goes to the log only.
  Future<LockWhy> _reason(bool refused, SyncStatus status) async {
    if (refused) return LockWhy.refused;
    if (status.unreached) {
      final up = await ref.read(networkUpProvider)().catchError((_) => true);
      return up ? LockWhy.notAnswering : LockWhy.noNetwork;
    }
    if (status.awaitingApproval) return LockWhy.notApproved;
    return LockWhy.notTaken;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return switch (_step) {
      LockStep.ask => _LockFrame(
        title: l.lockNotSentYet(widget.count),
        content: [
          Text(switch (widget.reach) {
            SendReach.connected => l.lockStopsSending,
            SendReach.noNetwork => l.lockNoNetwork,
          }),
          Text(l.lockStayOnPhone(widget.count)),
        ],
        actions: widget.reach == SendReach.connected
            ? [
                TextButton(onPressed: _lockNow, child: Text(l.lockNow)),
                TextButton(
                  onPressed: () => unawaited(_send()),
                  child: Text(l.lockSendThenLock),
                ),
              ]
            : [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(l.cancel),
                ),
                TextButton(onPressed: _lockNow, child: Text(l.lockNow)),
              ],
      ),
      LockStep.sending => PopScope(
        canPop: false,
        child: _LockFrame(
          closable: false,
          title: l.lockSending(_sending),
          content: [
            Text(l.lockWhenTheyReach(_sending)),
            const LinearProgressIndicator(),
          ],
          actions: [
            TextButton(onPressed: _lockNow, child: Text(l.lockNow)),
          ],
        ),
      ),
      LockStep.failed => _LockFrame(
        title: _left < _sending
            ? l.lockSomeNotSent(_left, _sending)
            : l.lockNotSent(_sending),
        content: [
          Text(switch (_why) {
            LockWhy.refused => l.lockRefused,
            LockWhy.noNetwork => l.lockNoNetwork,
            LockWhy.notAnswering => l.lockNotAnswering,
            LockWhy.notApproved => l.lockNotApproved,
            LockWhy.notTaken => l.lockNotTaken,
          }),
          // The ones still on the phone, which after a refusal may be
          // fewer than the title's (Miami screens, 2026-12-18).
          Text(l.lockStayOnPhone(_left)),
        ],
        actions: [
          TextButton(onPressed: _lockNow, child: Text(l.lockNow)),
          TextButton(
            onPressed: () => unawaited(_send()),
            child: Text(l.lockTryAgain),
          ),
        ],
      ),
    };
  }
}

/// One step of Lock's question. A dialog whose title fits in
/// [maxTitleLines]; past that (large text on a narrow phone), the same
/// content full screen, with the buttons in a bar along the bottom that
/// stays in view (Miami screens, 2026-12-18; Material 3 full-screen
/// dialogs, for compact screens). The words scroll either way.
class _LockFrame extends StatelessWidget {
  const _LockFrame({
    required this.title,
    required this.content,
    required this.actions,
    this.closable = true,
  });

  /// The most lines the title may take in the dialog (Miami screens,
  /// 2026-12-18).
  static const maxTitleLines = 3;

  final String title;
  final List<Widget> content;

  /// Its buttons, the suggested one last: at the end of the row side by
  /// side, on top when stacked (Miami screens, 2026-12-18).
  final List<Widget> actions;

  /// Whether it may be closed, leaving the person signed in: Back, a tap
  /// outside, or full screen the close button. Not while sending.
  final bool closable;

  /// The width an [AlertDialog]'s title has on this screen, as
  /// material_ui 1.11.1 lays it out (dialog.dart): the screen less the
  /// route's safe area and the dialog's 40 a side, at least 280; less the
  /// title's 24 a side, which shrinks to 8 as the text grows to 200%
  /// (`_scalePadding`). The dialog is sized to its words
  /// (IntrinsicWidth), so a title that wraps gets all of this; one that
  /// fits on a line may get less, and its count of one line holds.
  static double titleWidth(BuildContext context) {
    final media = MediaQuery.of(context);
    final scale = media.textScaler.scale(14) / 14;
    final padding = 24 * (1 - (scale.clamp(1, 2) - 1) * 2 / 3);
    final dialog = math.max(
      media.size.width - media.padding.horizontal - 2 * 40,
      280,
    );
    return dialog - 2 * padding;
  }

  /// The lines [title] takes in an [AlertDialog] on this screen.
  int _titleLines(BuildContext context, TextStyle? style) {
    final painter = TextPainter(
      text: TextSpan(text: title, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: titleWidth(context));
    final lines = painter.computeLineMetrics().length;
    painter.dispose();
    return lines;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titleStyle =
        theme.dialogTheme.titleTextStyle ?? theme.textTheme.headlineSmall;
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, p) in content.indexed) ...[
          if (i > 0) const SizedBox(height: 8),
          p,
        ],
      ],
    );
    if (_titleLines(context, titleStyle) <= maxTitleLines) {
      return AlertDialog(
        // Scrolls at large text sizes; the buttons stay in view.
        scrollable: true,
        title: Text(title),
        content: words,
        actions: actions,
        actionsOverflowDirection: VerticalDirection.up,
      );
    }
    return Dialog.fullscreen(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (closable)
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: EdgeInsets.all(4),
                  child: CloseButton(),
                ),
              ),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(24, closable ? 0 : 24, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: titleStyle),
                    const SizedBox(height: 16),
                    DefaultTextStyle.merge(
                      style: theme.textTheme.bodyMedium,
                      child: words,
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: OverflowBar(
                alignment: MainAxisAlignment.end,
                overflowAlignment: OverflowBarAlignment.end,
                overflowDirection: VerticalDirection.up,
                spacing: 8,
                children: actions,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The width a title of Lock's question gets in a dialog on this screen,
/// for a test to hold against the one Flutter gives it.
@visibleForTesting
double lockTitleWidth(BuildContext context) => _LockFrame.titleWidth(context);
