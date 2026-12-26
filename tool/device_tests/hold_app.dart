// Scarab as shipped, for measuring what its held sockets cost a real phone
// (tool/device_tests/run_hold_power.sh). Not a test: the real binding
// draws frames as the app does, not as flutter_test does (its
// fadePointers policy), and no driver connection to the laptop is open.
//
// On a fresh install it sets up its first person and joins the laptop
// main server through the session's own calls, not the screens (the
// phone's owner types the phone's screen lock when joining asks). It asks
// the main server for the timeline once (POST /start), keeps it in a file
// so a restart after a "closed" phase finds it, and keeps time by the main
// server's clock (the offset measured at /start), so the phone's clock
// being off does not move a sign-in into another phase.
//
// Each phase has begin (the app acts: signs in as the phase needs), start
// and end (the phone is read at both, by the script), then a tail before
// the next begin in which the script finishes its end reading and the app
// reports its state for the phase (POST /report). Nothing the app does
// falls between start and end except what the phase is about. Phase
// kinds, by name with any trailing digits dropped (none2 is a second
// none, for the noise between two like phases):
//   closed   the app is not running (the script stops and starts it)
//   none     signed in, live updates off: no socket held
//   beacon   as none, plus a held socket to the laptop's control port on
//            which the laptop sends BEACON_BYTES every BEACON_SECONDS
//            (the known load: shows what the meters see of a held socket
//            getting a small message, at a rate set here)
//   waiting  signed in, live updates on, not yet approved: the approval
//            watch is the only socket
//   live     signed in, live updates on, approved: live updates held
// The main server approves at the end of the waiting phase.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fhirant_server/fhirant_server.dart'
    show DeviceInvitation, DeviceJoinFailure;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/main.dart' as app;

/// The laptop main server's control port, over the Wi-Fi.
const _control = String.fromEnvironment('CONTROL');
const _beaconSeconds = int.fromEnvironment(
  'BEACON_SECONDS',
  defaultValue: 10,
);
const _beaconBytes = int.fromEnvironment('BEACON_BYTES', defaultValue: 1000);
const _pin = '482917';

/// Whether the next sign-in opens live updates (and the approval watch).
var _live = true;

/// Main server time minus this phone's time, in ms.
var _offset = 0;

DateTime _serverNow() => DateTime.now().add(Duration(milliseconds: _offset));

Future<void> main() async {
  await app.runScarab(
    extra: [liveUpdatesProvider.overrideWith((ref) => _live)],
  );
  try {
    await _run(await _container());
  } on Object catch (e, s) {
    await _log('error\t$e\t$s');
    await _post('/report', jsonEncode({'phase': 'error', 'error': '$e'}));
  }
}

/// The app's container: UncontrolledProviderScope carries it (a
/// ProviderScope builds one below itself).
Future<ProviderContainer> _container() async {
  for (var i = 0; i < 600; i++) {
    ProviderContainer? found;
    void visit(Element e) {
      if (found != null) return;
      final w = e.widget;
      if (w is UncontrolledProviderScope) {
        found = w.container;
        return;
      }
      e.visitChildren(visit);
    }

    final root = WidgetsBinding.instance.rootElement;
    if (root != null) visit(root);
    if (found != null) return found!;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  throw StateError('no UncontrolledProviderScope in 60 s');
}

Future<void> _log(String what) async {
  debugPrint('HOLD\t$what');
  final f = File('${(await getApplicationSupportDirectory()).path}/hold.log');
  await f.writeAsString(
    '${DateTime.now().toIso8601String()}\t$what\n',
    mode: FileMode.append,
    flush: true,
  );
}

Future<http.Response?> _post(String path, [String? body]) async {
  try {
    return await http
        .post(Uri.parse('$_control$path'), body: body)
        .timeout(const Duration(seconds: 20));
  } on Object catch (e) {
    await _log('post-error\t$path\t$e');
    return null;
  }
}

Future<SessionState> _settled(ProviderContainer c) async {
  for (;;) {
    final s = c.read(sessionProvider);
    if (s is! SessionStarting) return s;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

String _kind(String phase) => phase.replaceAll(RegExp(r'\d+$'), '');

Future<void> _run(ProviderContainer c) async {
  final session = c.read(sessionProvider.notifier);
  final file = File(
    '${(await getApplicationSupportDirectory()).path}/hold_timeline.json',
  );
  final state = await _settled(c);
  Map<String, dynamic> started;
  if (state is SessionNeedsFirstAccount) {
    if (_control.isEmpty) throw StateError('CONTROL was not given');
    await session.createFirstAccount(
      name: 'Live Tester',
      pin: _pin,
      work: Work(
        roles: {ScarabRole.clinician},
        occupation: Occupation.usual.first,
      ),
    );
    await session.recoveryCodeRecorded();
    await _log('setup\tdone; joining (the phone asks for its screen lock)');
    // A one-time code lives 10 min (fhirant deviceInvitationLifetime); the
    // owner may type the screen lock later than that (run 3 of 2026-12-26:
    // typed 10 min 23 s after the prompt, refused 401). A refused code is
    // replaced by a new one and the join asked again, 3 times at most
    // (30 min, the run's wait for the join).
    for (var attempt = 1; ; attempt++) {
      final qr = (await http.get(Uri.parse('$_control/qr'))).body;
      final invitation = DeviceInvitation.tryParse(qr);
      if (invitation == null) throw StateError('no invitation in $qr');
      try {
        await session.joinMainServer(invitation, confirmPin: _pin);
        break;
      } on DeviceJoinFailure catch (e) {
        if (e.status != 401 || attempt == 3) rethrow;
        await _log(
          'join\tcode refused (${e.status}); a new code, try '
          '${attempt + 1}',
        );
      }
    }
    await _log('join\tjoined');
    final sent = DateTime.now().millisecondsSinceEpoch;
    final r = await _post('/start');
    final got = DateTime.now().millisecondsSinceEpoch;
    if (r == null || r.statusCode != 200) {
      throw StateError('POST /start: ${r?.statusCode} ${r?.body}');
    }
    started = jsonDecode(r.body) as Map<String, dynamic>;
    // The main server's clock at the middle of the round trip.
    started['offset'] = (started['now'] as int) - (sent + got) ~/ 2;
    await file.writeAsString(jsonEncode(started), flush: true);
    await _log('timeline\t${jsonEncode(started)} rtt ${got - sent} ms');
  } else if (file.existsSync()) {
    // Started again after a closed phase.
    started = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    await _log('restart\t${state.runtimeType}');
  } else {
    // Joined, but the timeline was never kept: the main server answers
    // /start again with the same timeline.
    final sent = DateTime.now().millisecondsSinceEpoch;
    final r = await _post('/start');
    final got = DateTime.now().millisecondsSinceEpoch;
    if (r == null || r.statusCode != 200) {
      throw StateError('POST /start again: ${r?.statusCode} ${r?.body}');
    }
    started = jsonDecode(r.body) as Map<String, dynamic>;
    started['offset'] = (started['now'] as int) - (sent + got) ~/ 2;
    await file.writeAsString(jsonEncode(started), flush: true);
    await _log('restart\tno timeline kept; asked again');
  }
  _offset = started['offset'] as int;
  final timeline = (started['timeline'] as List).cast<Map<String, dynamic>>();
  for (final p in timeline) {
    final phase = p['phase'] as String;
    final kind = _kind(phase);
    DateTime at(String k) => DateTime.fromMillisecondsSinceEpoch(p[k] as int);
    if (!_serverNow().isBefore(at('next'))) continue;
    if (kind == 'closed') {
      // The script stops the app after begin and starts it at next.
      await _until(at('next'));
      continue;
    }
    if (_serverNow().isBefore(at('begin'))) await _until(at('begin'));
    await _signIn(c, live: kind == 'waiting' || kind == 'live');
    session.touch();
    WebSocket? beacon;
    final got = <DateTime>[];
    DateTime? opened;
    if (kind == 'beacon') {
      // Opened in the settle time, so its opening is not counted; the
      // report says when, and the checks fail it if after start.
      beacon =
          await WebSocket.connect(
              '${_control.replaceFirst('http', 'ws')}/beacon'
              '?every=$_beaconSeconds&bytes=$_beaconBytes',
              compression: CompressionOptions.compressionOff,
            )
            ..listen((_) => got.add(_serverNow()));
      opened = _serverNow();
    }
    await _until(at('end'));
    session.touch();
    // After the script's end reading, before the next begin.
    await _until(at('report'));
    await beacon?.close();
    final s = at('start');
    final e = at('end');
    await _report(c, phase, {
      if (kind == 'beacon') ...{
        'beaconOpened': opened!.millisecondsSinceEpoch,
        'beaconSeconds': _beaconSeconds,
        'beaconBytes': _beaconBytes,
        'beaconsInPhase': got
            .where((t) => !t.isBefore(s) && !t.isAfter(e))
            .length,
      },
    });
  }
  await _log('timeline\tdone');
}

Future<void> _until(DateTime t) async {
  final wait = t.difference(_serverNow());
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

Future<void> _report(
  ProviderContainer c,
  String phase, [
  Map<String, Object?> extra = const {},
]) async {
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
    ...extra,
  };
  await _log('report\t${jsonEncode(report)}');
  await _post('/report', jsonEncode(report));
}
