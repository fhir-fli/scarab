// A real fhirant main server on this laptop for the live-updates device
// test (integration_test/live_updates_test.dart, run by run_live.sh).
//
// dart run tool/device_tests/live_main_server.dart SERVER PHONE CONTROL
//
// SERVER: the main server's own https port, used only from this laptop.
// PHONE: a plain TCP relay to SERVER. The phone reaches it as its own
//   127.0.0.1:PHONE through `adb reverse`, and its codes name it. The relay
//   can be cut, which ends every connection through it and refuses new ones,
//   as when the phone loses the network; the main server keeps running.
// CONTROL: plain http, for the test on the phone (also through
//   `adb reverse`):
//   GET  /qr                  a fresh join code, as the main server's QR
//                             code carries it
//   POST /patient?id=&family= writes Patient/id at the main server directly,
//                             as someone there would
//   POST /cut, POST /restore  the relay
//   GET  /approved            how many phone people it has approved
//   POST /approve             approves every phone person waiting now
//                             (with HOLD_APPROVAL set)
//   GET  /bytes               what has gone through the relay so far:
//                             {"up":n,"down":n,"connections":n}
//   POST /mark?phase=         logs a mark line with the relay's counts,
//                             answered once run_approval_hold.sh has read
//                             the phone there (it touches the file named
//                             by MARK_DONE, a mark ago)
//   POST /start               (with ORDER set) starts the power-reading
//                             timeline and answers {"now": its clock,
//                             "timeline": [{"phase","begin","start",
//                             "end","report","next"}]} in epoch ms: the
//                             app acts at begin, the phone is counted
//                             from start to end, the app reports at
//                             report, and 3 s after a waiting phase's
//                             report the main server approves
//   GET  /timeline            the timeline, once started ("" before)
//   GET  /now                 this laptop's clock, epoch ms
//   POST /ping                the ping phase's known load
//   POST /report              the app's state at a phase end, logged
//   GET  /open                connections open through the relay now
// ORDER (comma-separated phases: closed, none, waiting, live), HOLD
// (minutes counted per phase) and SETTLE (seconds) in the environment set
// up the timeline (run_hold_power.sh). At each phase's start and end it
// logs a "phase" line with the relay's counts (bytes, connections open now
// and ever made), and every 5 s a "relay" line.
// ALLOW_FROM (an address): the control port answers only it and this
// laptop, so nobody else on the Wi-Fi can approve, cut or seed.
// Every phone person who asks to sync is approved as a clinician within a
// second, as the main server's administrator would; with HOLD_APPROVAL set
// in the environment, only when POST /approve asks.
//
// PHONE_HOST in the environment (this laptop's Wi-Fi address): the relay
// and the control port listen on every address and the codes name
// PHONE_HOST, so a phone on the same Wi-Fi reaches both with no cable (the
// battery reading, run_approval_hold.sh). Without it, 127.0.0.1 through
// `adb reverse`.
//
// Prints one line per event as it happens, with the time, to stdout.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:fhirant_crypto/fhirant_crypto.dart'
    show certificateDer, generateTlsIdentity;
import 'package:fhirant_db/fhirant_db.dart' show FhirAntDb;
import 'package:fhirant_server/fhirant_server.dart';
import 'package:http/http.dart' as http;

const _secret = 'a-device-test-secret-of-at-least-thirty-two-bytes';

// In UTC, so a clock change (daylight saving) cannot reorder the lines.
void _log(String line) =>
    stdout.writeln('${DateTime.now().toUtc().toIso8601String()}\t$line');

/// Each relay chunk logged as it passes ("chunk" lines), for reading the
/// phone's power around each one: CHUNKS in the environment.
final _chunks = Platform.environment['CHUNKS'] != null;

Future<void> main(List<String> args) async {
  final serverPort = int.parse(args[0]);
  final phonePort = int.parse(args[1]);
  final controlPort = int.parse(args[2]);

  // As a real main server keeps them (fhirant bin/server.dart).
  final db = FhirAntDb(NativeDatabase.memory())..savesSaverInVersion = true;
  await db.initialize();
  final server = FhirAntServer(db, jwtSecret: _secret, breachedPasswords: null);
  final tls = generateTlsIdentity();
  final certificate = (await Sha256().hash(
    certificateDer(tls.certificatePem),
  )).bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(':');
  await server.startHttps(serverPort, tls.privateKeyPem, tls.certificatePem);
  final direct = 'https://127.0.0.1:$serverPort';
  // The address the phone knows it by: the relay.
  final phoneHost = Platform.environment['PHONE_HOST'];
  final holdApproval = Platform.environment['HOLD_APPROVAL'] != null;
  final phoneBase = 'https://${phoneHost ?? '127.0.0.1'}:$phonePort';
  server.baseUrl = phoneBase;
  final id = await db.createUser(
    username: 'main-server-admin',
    passwordHash: 'not-a-hash',
    salt: 'not-a-salt',
    role: 'admin',
    scopes: jsonEncode(['system/*.*']),
  );
  final user = (await db.getUserById(id))!;
  final admin = JwtService(_secret).generateToken(
    subject: user.accountKey,
    scopes: ['system/*.*'],
    generation: user.tokenGeneration,
  );
  final client = AuditForwarder.pinnedClient(certificate);
  Map<String, String> auth([String? type]) => {
    'Authorization': 'Bearer $admin',
    'Content-Type': ?type,
  };

  // The relay.
  var cut = false;
  final open = <Socket>{};
  var up = 0;
  var down = 0;
  var connections = 0;
  var openNow = 0;
  final relay = await ServerSocket.bind(
    phoneHost == null ? InternetAddress.loopbackIPv4 : InternetAddress.anyIPv4,
    phonePort,
  );
  // What went through the relay, once a minute.
  Timer.periodic(const Duration(minutes: 1), (_) {
    _log('bytes	up $up	down $down	connections $connections');
  });
  relay.listen((phone) async {
    // Read now: once the far end resets, remoteAddress throws.
    String from;
    try {
      from = phone.remoteAddress.address;
    } on Object {
      phone.destroy();
      return;
    }
    if (cut) {
      phone.destroy();
      return;
    }
    final Socket upstream;
    try {
      upstream = await Socket.connect(InternetAddress.loopbackIPv4, serverPort);
    } on SocketException {
      phone.destroy();
      return;
    }
    connections++;
    _log('conn\t$from\topen ${openNow + 1}');
    openNow++;
    open
      ..add(phone)
      ..add(upstream);
    var closed = false;
    void close() {
      if (!closed) {
        closed = true;
        openNow--;
      }
      phone.destroy();
      upstream.destroy();
      open
        ..remove(phone)
        ..remove(upstream);
    }

    // A write to a socket the far end reset fails on its done future, not
    // in listen: unhandled, it killed this server when the app was
    // force-stopped (practice run 2026-12-25).
    unawaited(phone.done.then((_) => close(), onError: (Object _) => close()));
    unawaited(
      upstream.done.then((_) => close(), onError: (Object _) => close()),
    );
    phone.listen(
      (b) {
        up += b.length;
        if (_chunks) _log('chunk\tup\t${b.length}');
        if (!closed) upstream.add(b);
      },
      onDone: close,
      onError: (_) => close(),
    );
    upstream.listen(
      (b) {
        down += b.length;
        if (_chunks) _log('chunk\tdown\t${b.length}');
        if (!closed) phone.add(b);
      },
      onDone: close,
      onError: (_) => close(),
    );
  });

  // The administrator, approving each phone person who asks.
  final approved = <String>{};
  Future<void> approveWaiting() async {
    try {
      final r = await client.get(
        Uri.parse('$direct/admin/phone-people'),
        headers: auth(),
      );
      final people =
          (jsonDecode(r.body) as Map<String, dynamic>)['people']
              as List<dynamic>;
      for (final p in people.cast<Map<String, dynamic>>()) {
        final key = '${p['person_id']} ${p['client_id']}';
        if (p['status'] != 'waiting' || approved.contains(key)) continue;
        final a = await client.post(
          Uri.parse('$direct/admin/phone-people/approve'),
          headers: auth('application/json'),
          body: jsonEncode({
            'person_id': p['person_id'],
            'client_id': p['client_id'],
            'role': 'clinician',
          }),
        );
        if (a.statusCode == 200) approved.add(key);
        _log('approve\t$key\t${a.statusCode}');
      }
    } on Object catch (e) {
      _log('approve-error\t$e');
    }
  }

  // What the main server holds for each phone person, at each mark: a
  // phone that still says waiting after an approval is then told apart
  // from a main server that never approved it.
  Future<void> logPeople(String phase) async {
    try {
      final r = await client.get(
        Uri.parse('$direct/admin/phone-people'),
        headers: auth(),
      );
      final people =
          (jsonDecode(r.body) as Map<String, dynamic>)['people']
              as List<dynamic>;
      for (final p in people.cast<Map<String, dynamic>>()) {
        _log(
          'people\t$phase\t${p['person_id']} ${p['client_id']}\t${p['status']}',
        );
      }
    } on Object catch (e) {
      _log('people-error\t$phase\t$e');
    }
  }

  if (!holdApproval) {
    Timer.periodic(const Duration(seconds: 1), (_) => approveWaiting());
  }

  // The main server limits how fast one client writes (429); a write it
  // turns away for that waits as it asks (Retry-After) and goes again.
  Future<http.Response> limited(Future<http.Response> Function() send) async {
    for (;;) {
      final res = await send();
      if (res.statusCode != 429) return res;
      final wait = int.tryParse(res.headers['retry-after'] ?? '') ?? 1;
      await Future<void>.delayed(Duration(seconds: wait));
    }
  }

  Future<int> put(Map<String, dynamic> r) async {
    final res = await limited(
      () => client.put(
        Uri.parse('$direct/${r['resourceType']}/${r['id']}'),
        headers: auth('application/fhir+json'),
        body: jsonEncode(r),
      ),
    );
    if (res.statusCode >= 300) {
      _log('put-refused\t${r['resourceType']}/${r['id']}\t${res.statusCode}');
    }
    return res.statusCode;
  }

  Future<int> seed({
    required int patients,
    required int notes,
    required int labs,
    required int meds,
  }) async {
    final all = <Map<String, dynamic>>[
      for (var i = 0; i < patients; i++)
        _patient('seed-$i', 'Seed${i.toString().padLeft(3, '0')}'),
      _patient('big', 'Bigchart'),
      for (var i = 0; i < notes; i++) _note('big-note-$i', 'big', i),
      for (var i = 0; i < labs; i++) _lab('big-lab-$i', 'big', i),
      for (var i = 0; i < meds; i++) _med('big-med-$i', 'big', i),
    ];
    // In transactions of 100, so the main server's write limit is met.
    var n = 0;
    for (var i = 0; i < all.length; i += 100) {
      final part = all.sublist(i, (i + 100).clamp(0, all.length));
      final res = await limited(
        () => client.post(
          Uri.parse(direct),
          headers: auth('application/fhir+json'),
          body: jsonEncode({
            'resourceType': 'Bundle',
            'type': 'transaction',
            'entry': [
              for (final r in part)
                {
                  'resource': r,
                  'request': {
                    'method': 'PUT',
                    'url': '${r['resourceType']}/${r['id']}',
                  },
                },
            ],
          }),
        ),
      );
      if (res.statusCode < 300) {
        n += part.length;
      } else {
        _log('seed-refused\t$i\t${res.statusCode}\t${res.body}');
      }
    }
    _log('seed\t$n of ${all.length} written');
    return n;
  }

  final control = await HttpServer.bind(
    phoneHost == null ? InternetAddress.loopbackIPv4 : InternetAddress.anyIPv4,
    controlPort,
  );
  final timeline = <Map<String, dynamic>>[];
  Duration at(int ms) => Duration(
    milliseconds: (ms - DateTime.now().millisecondsSinceEpoch).clamp(
      0,
      1 << 40,
    ),
  );
  final allowFrom = Platform.environment['ALLOW_FROM'];
  control.listen((req) async {
    final res = req.response;
    var body = '';
    var status = 200;
    final from = req.connectionInfo?.remoteAddress;
    if (allowFrom != null &&
        from != null &&
        !from.isLoopback &&
        from.address != allowFrom) {
      _log('control-refused\t${from.address}\t${req.method} ${req.uri}');
      res.statusCode = 403;
      await res.close();
      return;
    }
    if (req.uri.path == '/beacon' &&
        WebSocketTransformer.isUpgradeRequest(req)) {
      // The known load: a held socket on which this laptop sends BYTES
      // every EVERY seconds, as the main server's heartbeat does down a
      // held socket, but at a rate set here. Uncompressed random bytes,
      // so BYTES is what goes over the air (a compressed run of one
      // letter went as about 12 bytes, review 2026-12-24).
      final every = int.tryParse(req.uri.queryParameters['every'] ?? '10');
      final bytes = int.tryParse(req.uri.queryParameters['bytes'] ?? '1000');
      if (every == null || every < 1 || bytes == null || bytes < 1) {
        _log('beacon-refused\t${req.uri}');
        req.response.statusCode = 400;
        await req.response.close();
        return;
      }
      final WebSocket ws;
      try {
        ws = await WebSocketTransformer.upgrade(
          req,
          compression: CompressionOptions.compressionOff,
        );
      } on Object catch (e) {
        _log('beacon-refused\t$e');
        return;
      }
      _log('beacon-open\tevery $every s\t$bytes B');
      var n = 0;
      final random = Random.secure();
      final t = Timer.periodic(Duration(seconds: every), (_) {
        n++;
        ws.add(
          Uint8List.fromList(
            List.generate(bytes, (_) => random.nextInt(256)),
          ),
        );
        _log('beacon-sent\t$n');
      });
      ws.listen(
        (_) {},
        onError: (Object e) {
          t.cancel();
          _log('beacon-error\tafter $n\t$e');
        },
        onDone: () {
          t.cancel();
          _log('beacon-closed\tafter $n');
        },
        cancelOnError: true,
      );
      return;
    }
    try {
      switch ((req.method, req.uri.path)) {
        case ('POST', '/start'):
          if (timeline.isEmpty) {
            final order = (Platform.environment['ORDER'] ?? '').split(',');
            if (order.toSet().length != order.length) {
              throw StateError('a phase name twice in ORDER: $order');
            }
            final hold = int.parse(Platform.environment['HOLD'] ?? '12');
            final settle = int.parse(Platform.environment['SETTLE'] ?? '60');
            var t = DateTime.now().millisecondsSinceEpoch + 5000;
            for (final phase in order) {
              final start = t + settle * 1000;
              final end = start + hold * 60000;
              timeline.add({
                'phase': phase,
                'begin': t,
                'start': start,
                'end': end,
                // The script's end reading takes about 5 s; then the app
                // reports, then (after a waiting phase) the approval; the
                // next phase begins after both.
                'report': end + 15000,
                'next': end + 30000,
              });
              t = end + 30000;
            }
            _log('timeline\t${jsonEncode(timeline)}');
            String counts() =>
                'up $up\tdown $down\topen $openNow\tconnections $connections';
            for (final p in timeline) {
              final phase = p['phase'] as String;
              Timer(at(p['start'] as int), () {
                _log('phase\t$phase-start\t${counts()}');
                unawaited(logPeople('$phase-start'));
              });
              Timer(at(p['end'] as int), () {
                _log('phase\t$phase-end\t${counts()}');
                unawaited(logPeople('$phase-end'));
              });
              if (phase.replaceAll(RegExp(r'\d+$'), '') == 'waiting') {
                Timer(at((p['report'] as int) + 3000), () {
                  _log('approving\t$phase');
                  unawaited(approveWaiting());
                });
              }
            }
            Timer(at(t + 60000), () => _log('timeline\tdone'));
            Timer.periodic(const Duration(seconds: 5), (_) {
              _log('relay\t${counts()}');
            });
          }
          body = jsonEncode({
            'now': DateTime.now().millisecondsSinceEpoch,
            'timeline': timeline,
          });
        case ('POST', '/ping'):
          body = 'pong';
        case ('GET', '/timeline'):
          body = timeline.isEmpty ? '' : jsonEncode(timeline);
        case ('GET', '/now'):
          body = '${DateTime.now().millisecondsSinceEpoch}';
        case ('POST', '/report'):
          _log('report\t${await utf8.decoder.bind(req).join()}');
        case ('GET', '/open'):
          body = '$openNow';
        case ('GET', '/qr'):
          final r = await client.post(
            Uri.parse('$direct/admin/device-invitations'),
            headers: auth('application/json'),
            body: jsonEncode({'name': 'Emulator'}),
          );
          final code = (jsonDecode(r.body) as Map<String, dynamic>)['code'];
          body = DeviceInvitation(
            mainServer: phoneBase,
            code: code as String,
            certificate: certificate,
          ).toQr();
        case ('POST', '/patient'):
          final pid = req.uri.queryParameters['id']!;
          final family = req.uri.queryParameters['family']!;
          final r = await client.put(
            Uri.parse('$direct/Patient/$pid'),
            headers: auth('application/fhir+json'),
            body: jsonEncode({
              'resourceType': 'Patient',
              'id': pid,
              'name': [
                {'family': family},
              ],
            }),
          );
          status = r.statusCode;
        case ('POST', '/put'):
          // A resource as JSON, written at the main server as it is.
          final json = await utf8.decoder.bind(req).join();
          status = await put(jsonDecode(json) as Map<String, dynamic>);
        case ('POST', '/seed'):
          // A full phone (Miami screens, 2026-12-23): PATIENTS patients,
          // and one chart, Patient/big, with NOTES notes, LABS lab results
          // and MEDS medicines.
          final q = req.uri.queryParameters;
          final t = Stopwatch()..start();
          final n = await seed(
            patients: int.parse(q['patients'] ?? '200'),
            notes: int.parse(q['notes'] ?? '100'),
            labs: int.parse(q['labs'] ?? '300'),
            meds: int.parse(q['meds'] ?? '50'),
          );
          body = '$n written in ${t.elapsedMilliseconds} ms';
        case ('POST', '/burst'):
          // N patients, GAP ms apart, as a sync brings in a burst; answered
          // at once, written after.
          final q = req.uri.queryParameters;
          final n = int.parse(q['n'] ?? '20');
          final gap = int.parse(q['gap'] ?? '100');
          final tag = q['tag'] ?? 'burst';
          unawaited(() async {
            for (var i = 0; i < n; i++) {
              await put(_patient('$tag-$i', 'Burst$tag$i'));
              await Future<void>.delayed(Duration(milliseconds: gap));
            }
            _log('burst\t$tag\t$n written');
          }());
        case ('POST', '/cut'):
          cut = true;
          for (final s in open.toList()) {
            s.destroy();
          }
          open.clear();
        case ('POST', '/restore'):
          cut = false;
        case ('GET', '/approved'):
          body = '${approved.length}';
        case ('POST', '/approve'):
          await approveWaiting();
          body = '${approved.length}';
        case ('POST', '/mark'):
          final phase = req.uri.queryParameters['phase']!;
          _log('mark\t$phase\tup $up\tdown $down\tconnections $connections');
          await logPeople(phase);
          // The phone's counts are read by the script at this line; the
          // phase starts or ends once they are.
          final done = Platform.environment['MARK_DONE'];
          if (done != null) {
            final f = File('$done.$phase');
            for (var i = 0; i < 600 && !f.existsSync(); i++) {
              await Future<void>.delayed(const Duration(milliseconds: 100));
            }
          }
        case ('GET', '/bytes'):
          body = jsonEncode({
            'up': up,
            'down': down,
            'connections': connections,
          });
        default:
          status = 404;
      }
    } on Object catch (e) {
      status = 500;
      body = '$e';
    }
    _log('control\t${req.method} ${req.uri}\t$status');
    res
      ..statusCode = status
      ..write(body);
    await res.close();
  });

  _log('listening\tserver $serverPort phone $phonePort control $controlPort');
}

Map<String, dynamic> _patient(String id, String family) => {
  'resourceType': 'Patient',
  'id': id,
  'name': [
    {
      'family': family,
      'given': ['Test'],
    },
  ],
};

/// A day in 2026 for item [i], so items spread over the year.
String _day(int i) =>
    DateTime.utc(2026).add(Duration(days: i % 350)).toIso8601String();

Map<String, dynamic> _note(String id, String patient, int i) => {
  'resourceType': 'DocumentReference',
  'id': id,
  'status': 'current',
  'docStatus': 'final',
  'type': {
    'coding': [
      {
        'system': 'http://loinc.org',
        'code': '11506-3',
        'display': 'Progress note',
      },
    ],
  },
  'subject': {'reference': 'Patient/$patient'},
  'date': _day(i),
  'content': [
    {
      'attachment': {
        'contentType': 'text/plain',
        'data': base64Encode(utf8.encode('Progress note $i. Seen.')),
      },
    },
  ],
};

Map<String, dynamic> _lab(String id, String patient, int i) => {
  'resourceType': 'Observation',
  'id': id,
  'status': 'final',
  'category': [
    {
      'coding': [
        {
          'system':
              'http://terminology.hl7.org/CodeSystem/observation-category',
          'code': 'laboratory',
        },
      ],
    },
  ],
  'code': {
    'coding': [
      {'system': 'http://loinc.org', 'code': '718-7', 'display': 'Hemoglobin'},
    ],
    'text': 'Hemoglobin',
  },
  'subject': {'reference': 'Patient/$patient'},
  'effectiveDateTime': _day(i),
  'valueQuantity': {
    'value': 10 + (i % 50) / 10,
    'unit': 'g/dL',
    'system': 'http://unitsofmeasure.org',
    'code': 'g/dL',
  },
};

Map<String, dynamic> _med(String id, String patient, int i) => {
  'resourceType': 'MedicationRequest',
  'id': id,
  'status': 'active',
  'intent': 'order',
  'medicationCodeableConcept': {'text': 'Medicine $i 500 mg'},
  'subject': {'reference': 'Patient/$patient'},
  'authoredOn': _day(i),
};
