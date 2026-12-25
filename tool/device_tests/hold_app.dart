// Scarab as shipped, for measuring what its held sockets cost a real phone
// (tool/device_tests/run_hold_power.sh). Not a test: the real binding
// draws frames as the app does, not as flutter_test does (its
// fadePointers policy), and no driver connection to the laptop is open.
//
// On a fresh install it sets up its first person and joins the laptop
// main server through the session's own calls, not the screens (the
// phone's owner types the phone's screen lock when joining asks). It asks
// the main server for the timeline once (POST /start), keeps it in a file
// so a restart after the "closed" phase finds it, and from then on sends
// nothing of its own during a phase. At each phase boundary it signs in
// as the phase needs, then, a settle time later, reports its state for
// the phase that ended (POST /report). Phases:
//   closed   the app is not running (the script stops and starts it)
//   none     signed in, live updates off: no socket held
//   waiting  signed in, live updates on, not yet approved: the approval
//            watch is the only socket
//   live     signed in, live updates on, approved: live updates held
// The main server approves at the end of the waiting phase.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fhirant_server/fhirant_server.dart' show DeviceInvitation;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/main.dart' as app;

/// The laptop main server's control port, over the Wi-Fi.
const _control = String.fromEnvironment('CONTROL');
const _pin = '482917';

/// Whether the next sign-in opens live updates (and the approval watch).
var _live = true;

Future<void> main() async {
  await app.runScarab(
    extra: [liveUpdatesProvider.overrideWith((ref) => _live)],
  );
  await _run(await _container());
}

/// The app's container, once its first frame is up.
Future<ProviderContainer> _container() async {
  for (;;) {
    ProviderContainer? found;
    void visit(Element e) {
      if (found != null) return;
      if (e.widget is UncontrolledProviderScope || e.widget is ProviderScope) {
        e.visitChildren((c) => found ??= ProviderScope.containerOf(c));
        return;
      }
      e.visitChildren(visit);
    }

    final root = WidgetsBinding.instance.rootElement;
    if (root != null) visit(root);
    if (found != null) return found!;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

Future<void> _log(String what) async {
  final f = File('${(await getApplicationSupportDirectory()).path}/hold.log');
  await f.writeAsString(
    '${DateTime.now().toIso8601String()}\t$what\n',
    mode: FileMode.append,
    flush: true,
  );
  debugPrint('HOLD\t$what');
}

Future<SessionState> _settled(ProviderContainer c) async {
  for (;;) {
    final s = c.read(sessionProvider);
    if (s is! SessionStarting) return s;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

Future<void> _run(ProviderContainer c) async {
  final session = c.read(sessionProvider.notifier);
  final file = File(
    '${(await getApplicationSupportDirectory()).path}/hold_timeline.json',
  );
  final state = await _settled(c);
  List<Map<String, dynamic>> timeline;
  if (state is SessionNeedsFirstAccount) {
    await session.createFirstAccount(
      name: 'Live Tester',
      pin: _pin,
      work: Work(
        roles: {ScarabRole.clinician},
        occupation: Occupation.usual.first,
      ),
    );
    await session.recoveryCodeRecorded();
    final qr = (await http.get(Uri.parse('$_control/qr'))).body;
    final invitation = DeviceInvitation.tryParse(qr);
    if (invitation == null) {
      await _log('setup\tno invitation in $qr');
      return;
    }
    await _log('setup\tdone; joining (the phone asks for its screen lock)');
    await session.joinMainServer(invitation, confirmPin: _pin);
    await _log('join\tjoined');
    final r = await http.post(Uri.parse('$_control/start'));
    await file.writeAsString(r.body, flush: true);
    timeline = (jsonDecode(r.body) as List).cast<Map<String, dynamic>>();
    await _log('timeline\t${r.body}');
  } else {
    // Started again after the closed phase.
    timeline = (jsonDecode(await file.readAsString()) as List)
        .cast<Map<String, dynamic>>();
    await _log('restart\t${state.runtimeType}');
  }
  for (final p in timeline) {
    final phase = p['phase'] as String;
    final begin = DateTime.fromMillisecondsSinceEpoch(p['begin'] as int);
    final end = DateTime.fromMillisecondsSinceEpoch(p['end'] as int);
    final now = DateTime.now();
    if (!now.isBefore(end)) continue;
    if (phase == 'closed') {
      // The script stops the app 20 s after [begin] (after the last
      // phase's report) and starts it at [end].
      await _until(end);
      continue;
    }
    if (now.isBefore(begin)) await _until(begin);
    await _signIn(c, live: phase != 'none');
    session.touch();
    await _until(end);
    // Within the next phase's settle time, before its counts start.
    session.touch();
    await _report(c, phase);
  }
  await _log('timeline\tdone');
}

Future<void> _until(DateTime t) async {
  final wait = t.difference(DateTime.now());
  if (wait > Duration.zero) await Future<void>.delayed(wait);
}

/// Signed in, with live updates [live]: a new sign-in when they differ,
/// since the session reads them at sign-in.
Future<void> _signIn(ProviderContainer c, {required bool live}) async {
  final session = c.read(sessionProvider.notifier);
  var s = c.read(sessionProvider);
  if (s is SessionUnlocked && _live == live) return;
  if (s is SessionUnlocked) await session.lock();
  _live = live;
  c.invalidate(liveUpdatesProvider);
  s = c.read(sessionProvider);
  if (s is! SessionLocked) {
    await _log('sign-in\tnot locked: ${s.runtimeType}');
    return;
  }
  await session.unlock(accountId: s.accounts.first.id, pin: _pin);
  await _log('sign-in\tlive=$live ${c.read(sessionProvider).runtimeType}');
}

Future<void> _report(ProviderContainer c, String phase) async {
  // Read fresh: each sign-in has its own sync and status.
  final s = c.read(sessionProvider);
  final status = c.read(sessionProvider.notifier).syncStatus?.value;
  final report = {
    'phase': phase,
    'signedIn': s is SessionUnlocked,
    'live': status?.live,
    'awaitingApproval': status?.awaitingApproval,
    'running': status?.running,
    'problem': status?.problem,
    'liveSetting': _live,
  };
  await _log('report\t${jsonEncode(report)}');
  try {
    await http.post(Uri.parse('$_control/report'), body: jsonEncode(report));
  } on Object catch (e) {
    await _log('report-error\t$e');
  }
}
