import 'dart:convert';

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

  /// Starts one. Stop it with [stop].
  static Future<MainServerRig> start() async {
    final db = FhirAntDb(NativeDatabase.memory());
    await db.initialize();
    final server = FhirAntServer(
      db,
      jwtSecret: _secret,
      breachedPasswords: null,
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

  /// Stops it; a second call does nothing.
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    await server.stop();
    await db.close();
  }
}
