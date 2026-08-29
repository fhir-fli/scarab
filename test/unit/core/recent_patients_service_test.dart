import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/services/recent_patients_service.dart';

void main() {
  group('RecentPatientsService', () {
    late RecentPatientsService service;

    setUp(() {
      service = RecentPatientsService();
    });

    test('starts empty', () {
      expect(service.getRecent(), isEmpty);
    });

    test('addRecent adds a patient', () {
      service.addRecent('p1');
      final recent = service.getRecent();
      expect(recent, hasLength(1));
      expect(recent.first.patientId, 'p1');
    });

    test('addRecent moves existing patient to top', () {
      service
        ..addRecent('p1')
        ..addRecent('p2')
        ..addRecent('p1');

      final recent = service.getRecent();
      expect(recent, hasLength(2));
      expect(recent[0].patientId, 'p1');
      expect(recent[1].patientId, 'p2');
    });

    test('addRecent keeps most recent first', () {
      service
        ..addRecent('p1')
        ..addRecent('p2')
        ..addRecent('p3');

      final recent = service.getRecent();
      expect(recent[0].patientId, 'p3');
      expect(recent[1].patientId, 'p2');
      expect(recent[2].patientId, 'p1');
    });

    test('limits to 20 entries', () {
      for (var i = 0; i < 25; i++) {
        service.addRecent('p$i');
      }

      final recent = service.getRecent();
      expect(recent, hasLength(20));
      // Most recent should be p24.
      expect(recent.first.patientId, 'p24');
      // Oldest kept should be p5 (p0-p4 evicted).
      expect(recent.last.patientId, 'p5');
    });

    test('records timestamp with each entry', () {
      final before = DateTime.now();
      service.addRecent('p1');
      final after = DateTime.now();

      final entry = service.getRecent().first;
      expect(
        entry.lastOpened.isAfter(before) ||
            entry.lastOpened.isAtSameMomentAs(before),
        isTrue,
      );
      expect(
        entry.lastOpened.isBefore(after) ||
            entry.lastOpened.isAtSameMomentAs(after),
        isTrue,
      );
    });

    test('clearOld removes entries older than 30 days', () {
      service
        ..addRecent('p1')
        // Manually inject an old entry for testing.
        ..addRecentWithTimestamp(
          'p-old',
          DateTime.now().subtract(const Duration(days: 31)),
        );

      // Deliberately not part of the cascade above: that is the arrangement,
      // this is the call under test.
      // ignore: cascade_invocations
      service.clearOld();

      final recent = service.getRecent();
      expect(recent, hasLength(1));
      expect(recent.first.patientId, 'p1');
    });

    test('getRecent filters out entries older than 30 days', () {
      service
        ..addRecent('p1')
        ..addRecentWithTimestamp(
          'p-old',
          DateTime.now().subtract(const Duration(days: 31)),
        );

      // getRecent should automatically exclude old entries.
      final recent = service.getRecent();
      expect(recent, hasLength(1));
      expect(recent.first.patientId, 'p1');
    });
  });
}
