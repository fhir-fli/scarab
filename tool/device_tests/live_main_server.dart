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
// Every phone person who asks to sync is approved as a clinician within a
// second, as the main server's administrator would.
//
// Prints one line per event as it happens, with the time, to stdout.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:fhirant_crypto/fhirant_crypto.dart'
    show certificateDer, generateTlsIdentity;
import 'package:fhirant_db/fhirant_db.dart' show FhirAntDb;
import 'package:fhirant_server/fhirant_server.dart';

const _secret = 'a-device-test-secret-of-at-least-thirty-two-bytes';

void _log(String line) =>
    stdout.writeln('${DateTime.now().toIso8601String()}\t$line');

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
  final phoneBase = 'https://127.0.0.1:$phonePort';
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
  final relay = await ServerSocket.bind(
    InternetAddress.loopbackIPv4,
    phonePort,
  );
  relay.listen((phone) async {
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
    open
      ..add(phone)
      ..add(upstream);
    void close() {
      phone.destroy();
      upstream.destroy();
      open
        ..remove(phone)
        ..remove(upstream);
    }

    phone.listen(upstream.add, onDone: close, onError: (_) => close());
    upstream.listen(phone.add, onDone: close, onError: (_) => close());
  });

  // The administrator, approving each phone person who asks.
  final approved = <String>{};
  Timer.periodic(const Duration(seconds: 1), (_) async {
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
  });

  final control = await HttpServer.bind(
    InternetAddress.loopbackIPv4,
    controlPort,
  );
  control.listen((req) async {
    final res = req.response;
    var body = '';
    var status = 200;
    try {
      switch ((req.method, req.uri.path)) {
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
