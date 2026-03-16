/// Tracks recently opened patient charts.
///
/// Stored in memory for now. Phase 2 will persist to local storage.
class RecentPatientsService {
  final List<RecentPatientEntry> _entries = [];

  static const _maxEntries = 20;
  static const _maxAge = Duration(days: 30);

  /// Returns recent patients, most recent first.
  /// Filters out entries older than 30 days.
  List<RecentPatientEntry> getRecent() {
    final cutoff = DateTime.now().subtract(_maxAge);
    _entries.removeWhere((e) => e.lastOpened.isBefore(cutoff));
    return List.unmodifiable(_entries);
  }

  /// Add a patient to the recent list, or move to top if already present.
  void addRecent(String patientId) {
    addRecentWithTimestamp(patientId, DateTime.now());
  }

  /// Add with a specific timestamp (used for testing).
  void addRecentWithTimestamp(String patientId, DateTime timestamp) {
    _entries
      ..removeWhere((e) => e.patientId == patientId)
      ..insert(0, RecentPatientEntry(patientId, timestamp));
    if (_entries.length > _maxEntries) {
      _entries.removeRange(_maxEntries, _entries.length);
    }
  }

  /// Remove entries older than 30 days.
  void clearOld() {
    final cutoff = DateTime.now().subtract(_maxAge);
    _entries.removeWhere((e) => e.lastOpened.isBefore(cutoff));
  }
}

/// A single entry in the recent patients list.
class RecentPatientEntry {
  const RecentPatientEntry(this.patientId, this.lastOpened);

  final String patientId;
  final DateTime lastOpened;
}
