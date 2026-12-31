import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:fhirant_crypto/fhirant_crypto.dart'
    show certificateDer, generateTlsIdentity;
import 'package:fhirant_db/fhirant_db.dart' show FhirAntDb;
import 'package:fhirant_server/fhirant_server.dart';

const _secret = 'a-test-secret-of-at-least-thirty-two-bytes-long';

/// A real fhirant main server, running in this process over https with a
/// certificate of its own, as on its phone (SCREEN-JOIN section 6). Codes
/// come from its own Administration route, POST /admin/device-invitations.
class MainServerRig {
  MainServerRig._(
    this.db,
    this.server,
    this.base,
    this.certificate,
    this._admin,
  );

  /// Starts one. Stop it with [stop]. [authMaxRequests] is how many
  /// sign-ins a minute it takes from one address (fhirant's own default
  /// when null, 10): a test in which people sign in more often than that
  /// raises it.
  static Future<MainServerRig> start({int? authMaxRequests}) async {
    // As a real main server keeps them (fhirant bin/server.dart): who saved
    // each version is in the version itself, not a version_savers row.
    final db = FhirAntDb(NativeDatabase.memory())..savesSaverInVersion = true;
    await db.initialize();
    final server = authMaxRequests == null
        ? FhirAntServer(db, jwtSecret: _secret, breachedPasswords: null)
        : FhirAntServer(
            db,
            jwtSecret: _secret,
            breachedPasswords: null,
            authMaxRequests: authMaxRequests,
          );
    final tls = generateTlsIdentity();
    final hash = await Sha256().hash(certificateDer(tls.certificatePem));
    final certificate = hash.bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join(':');
    await server.startHttps(0, tls.privateKeyPem, tls.certificatePem);
    final base = 'https://127.0.0.1:${server.port}';
    server.baseUrl = base;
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
    return MainServerRig._(db, server, base, certificate, admin);
  }

  final FhirAntDb db;
  final FhirAntServer server;

  /// Its address, https.
  final String base;

  /// The SHA-256 fingerprint of its certificate.
  final String certificate;

  final String _admin;
  bool _stopped = false;

  /// A fresh one-time code, as the main server's QR code carries it, read
  /// back as the phone reads it. [pin] replaces the certificate fingerprint
  /// in the code.
  Future<DeviceInvitation> invitation({String? pin}) async {
    final client = AuditForwarder.pinnedClient(certificate);
    try {
      final r = await client.post(
        Uri.parse('$base/admin/device-invitations'),
        headers: {
          'Authorization': 'Bearer $_admin',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'name': 'Ward phone 1'}),
      );
      if (r.statusCode != 201) {
        throw StateError('no code: ${r.statusCode} ${r.body}');
      }
      final code = (jsonDecode(r.body) as Map<String, dynamic>)['code'];
      return DeviceInvitation.tryParse(
        DeviceInvitation(
          mainServer: base,
          code: code as String,
          certificate: pin ?? certificate,
        ).toQr(),
      )!;
    } finally {
      client.close();
    }
  }

  /// The people phones have asked to sync as, by person id, with their
  /// state there: waiting, approved or refused.
  Future<Map<String, String>> asks() async {
    final client = AuditForwarder.pinnedClient(certificate);
    try {
      final r = await client.get(
        Uri.parse('$base/admin/phone-people'),
        headers: {'Authorization': 'Bearer $_admin'},
      );
      if (r.statusCode != 200) {
        throw StateError('no list: ${r.statusCode} ${r.body}');
      }
      return {
        for (final p
            in (jsonDecode(r.body) as Map<String, dynamic>)['people']
                as List<dynamic>)
          (p as Map<String, dynamic>)['person_id'] as String:
              p['status'] as String,
      };
    } finally {
      client.close();
    }
  }

  /// Its administrator approves [personId] on every phone that asked to
  /// sync as them, as a clinician unless another [role] is given. With
  /// [canAddPeople] their account there may write other people's
  /// Practitioner and PractitionerRole (fhirant #215, `User.canAddPeople`):
  /// without it, a colleague they add on the phone is refused there.
  Future<void> approve(
    String personId, {
    String role = 'clinician',
    bool canAddPeople = false,
  }) async {
    final client = AuditForwarder.pinnedClient(certificate);
    try {
      final r = await client.get(
        Uri.parse('$base/admin/phone-people'),
        headers: {'Authorization': 'Bearer $_admin'},
      );
      final asks = [
        for (final p
            in (jsonDecode(r.body) as Map<String, dynamic>)['people']
                as List<dynamic>)
          if ((p as Map<String, dynamic>)['person_id'] == personId) p,
      ];
      if (asks.isEmpty) throw StateError('$personId has not been asked for');
      for (final p in asks) {
        final a = await client.post(
          Uri.parse('$base/admin/phone-people/approve'),
          headers: {
            'Authorization': 'Bearer $_admin',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'person_id': personId,
            'client_id': p['client_id'],
            'role': role,
            'can_add_people': canAddPeople,
          }),
        );
        if (a.statusCode != 200) {
          throw StateError('not approved: ${a.statusCode} ${a.body}');
        }
      }
    } finally {
      client.close();
    }
  }

  /// Its administrator changes [personId]'s role there, as its users
  /// page does (`PUT /admin/users/<id>/role`): approving again keeps the
  /// role first given (fhirant `approvePersonPhone`).
  Future<void> setRole(String personId, String role) async {
    final user = await db.getUserByPersonId(personId);
    if (user == null) throw StateError('$personId is not approved');
    final client = AuditForwarder.pinnedClient(certificate);
    try {
      final r = await client.put(
        Uri.parse('$base/admin/users/${user.id}/role'),
        headers: {
          'Authorization': 'Bearer $_admin',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'role': role}),
      );
      if (r.statusCode != 200) {
        throw StateError('role not set: ${r.statusCode} ${r.body}');
      }
    } finally {
      client.close();
    }
  }

  /// Writes Patient/[id] with family name [family] at the main server
  /// through its REST API, as someone there would, so its live updates go
  /// out (as fhirant's live_phone_test writes).
  Future<void> putPatient(String id, String family) async {
    final client = AuditForwarder.pinnedClient(certificate);
    try {
      final r = await client.put(
        Uri.parse('$base/Patient/$id'),
        headers: {
          'Authorization': 'Bearer $_admin',
          'Content-Type': 'application/fhir+json',
        },
        body: jsonEncode({
          'resourceType': 'Patient',
          'id': id,
          'name': [
            {'family': family},
          ],
        }),
      );
      if (r.statusCode != 200 && r.statusCode != 201) {
        throw StateError('Patient not written: ${r.statusCode} ${r.body}');
      }
    } finally {
      client.close();
    }
  }

  /// Who it recorded as saving each version of [key] (`Type/id`).
  Future<Map<String, String>> savers(String key) async =>
      (await db.versionSavers([key]))[key] ?? const {};

  /// Stops it; a second call does nothing.
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    await server.stop();
    await db.close();
  }
}

/// What a main server that goes wrong does, for [BrokenMainServer].
enum Breakage {
  /// Reads the request, then drops the connection with no answer.
  drop,

  /// Answers with an HTTP status of its own ([BrokenMainServer.status]).
  status,

  /// Plain http at the address the code says is https.
  plainHttp,

  /// Answers 503 with an `error` that is not a string (fhirant's join
  /// threw a TypeError for it before fhirant #176).
  oddAnswer,
}

/// A server at a main server's address that goes wrong in one way, over
/// TLS with a certificate of its own unless [Breakage.plainHttp].
class BrokenMainServer {
  BrokenMainServer._(this._close, this.base, this.certificate);

  static Future<BrokenMainServer> start(
    Breakage breakage, {
    int status = 503,
  }) async {
    if (breakage == Breakage.plainHttp) {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        r.response.statusCode = 201;
        await r.response.close();
      });
      return BrokenMainServer._(
        () => server.close(force: true),
        'https://127.0.0.1:${server.port}',
        List.filled(32, '00').join(':'),
      );
    }
    final tls = generateTlsIdentity();
    final context = SecurityContext()
      ..useCertificateChainBytes(utf8.encode(tls.certificatePem))
      ..usePrivateKeyBytes(utf8.encode(tls.privateKeyPem));
    final hash = await Sha256().hash(certificateDer(tls.certificatePem));
    final certificate = hash.bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join(':');
    if (breakage == Breakage.status || breakage == Breakage.oddAnswer) {
      final server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        context,
      );
      server.listen((r) async {
        await r.drain<void>();
        r.response.statusCode = breakage == Breakage.oddAnswer ? 503 : status;
        if (breakage == Breakage.oddAnswer) {
          r.response.headers.contentType = ContentType.json;
          r.response.write('{"error":{"code":503}}');
        }
        await r.response.close();
      });
      return BrokenMainServer._(
        () => server.close(force: true),
        'https://127.0.0.1:${server.port}',
        certificate,
      );
    }
    final server = await SecureServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    server.listen((socket) {
      final seen = <int>[];
      socket.listen((bytes) {
        seen.addAll(bytes);
        if (utf8.decode(seen, allowMalformed: true).contains('\r\n\r\n')) {
          socket.destroy();
        }
      }, onError: (_) {});
    });
    return BrokenMainServer._(
      server.close,
      'https://127.0.0.1:${server.port}',
      certificate,
    );
  }

  final Future<Object?> Function() _close;

  /// Its address.
  final String base;

  /// The fingerprint a code for it would carry.
  final String certificate;

  /// A code naming it.
  DeviceInvitation invitation() => DeviceInvitation(
    mainServer: base,
    code: 'a-code',
    certificate: certificate,
  );

  Future<void> stop() async => _close();
}

/// Passes bytes between a phone and [MainServerRig] at the TCP level, so
/// the main server's own certificate still answers. The handshake goes
/// through at once; once the phone has written a second time (its TLS
/// Finished, with or before its request), everything the main server sends
/// back is held for [hold]. So the main server gets the request and acts on
/// it, and its answer comes late (review of #27: holding the handshake too
/// called the join off before anything was sent).
///
/// [held] completes when the first answer is held back: the phone's
/// request is in and it is waiting. A test that needs a join in flight
/// waits for it rather than for a fixed time, which a loaded machine can
/// outlast (two tests failed once under `flutter test -j 4`, 2026-12-16).
class SlowRoad {
  SlowRoad._(this._server, this.base, this._held, this._waiting);

  static Future<SlowRoad> start(
    MainServerRig main,
    Duration hold, {
    bool Function()? holding,
    bool Function()? swallowing,
  }) async {
    final held = Completer<void>();
    final waiting = <Completer<void>>[];
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((phone) async {
      // A connection that goes nowhere: nothing is answered, not even
      // the TLS handshake, as on a network that has stalled.
      if (swallowing?.call() ?? false) {
        phone.listen((_) {}, onError: (_) {});
        return;
      }
      final to = await Socket.connect(
        InternetAddress.loopbackIPv4,
        main.server.port!,
      );
      // A write to a side that has closed fails later, on the socket's
      // done future, where the try around add() below does not catch it:
      // unhandled, it fails whichever test is running ("SocketException:
      // Broken pipe", seen once in CI, 2026-12-31, in the lock-while-
      // connecting test; the same error from add() after the other end
      // closed, and none with done handled, 3 of 3 each in a probe of two
      // bare sockets).
      unawaited(phone.done.then((_) {}, onError: (_) {}));
      unawaited(to.done.then((_) {}, onError: (_) {}));
      var phoneWrites = 0;
      phone.listen(
        (bytes) {
          phoneWrites++;
          to.add(bytes);
        },
        onDone: to.destroy,
        onError: (_) => to.destroy(),
      );
      // Each chunk goes on in the order it came, once its own hold is over
      // (a chunk let through while an earlier one is held would scramble
      // the TLS stream).
      var sent = Future<void>.value();
      to.listen(
        (bytes) {
          final wait = phoneWrites >= 2 && (holding?.call() ?? true);
          if (wait) {
            if (!held.isCompleted) held.complete();
            for (final w in waiting) {
              if (!w.isCompleted) w.complete();
            }
            waiting.clear();
          }
          final over = wait ? Future<void>.delayed(hold) : Future<void>.value();
          sent = sent.then((_) => over).then((_) {
            try {
              phone.add(bytes);
            } on Object {
              // The phone gave up and closed.
            }
          });
        },
        onDone: () => sent.then((_) => phone.destroy()),
        onError: (_) => sent.then((_) => phone.destroy()),
      );
    });
    return SlowRoad._(
      server,
      'https://127.0.0.1:${server.port}',
      held,
      waiting,
    );
  }

  final ServerSocket _server;
  final Completer<void> _held;
  final List<Completer<void>> _waiting;

  /// Completes once the phone's request is in and its answer held.
  Future<void> get held => _held.future;

  /// Completes when an answer is next held back, from now on.
  Future<void> nextHold() {
    final w = Completer<void>();
    _waiting.add(w);
    return w.future;
  }

  /// The address to give the phone instead of the main server's.
  final String base;

  Future<void> stop() => _server.close();
}
