import 'dart:async';
import 'dart:convert';

import 'package:fhir_r4/fhir_r4.dart' show Resource;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart'
    show AsyncNotifierProviderFamily, ProviderListenable;
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/shared/providers/store_provider.dart';

/// Screens that show records redraw when the records they show change,
/// whoever changed them: a save on this phone, or a record sync or live
/// updates brought in (Grey 2026-12-23, "yes" to each screen watching only
/// its own records and redrawing only when they change).
///
/// This is the pattern of Flutter's architecture guide: the data layer
/// offers a stream, and "When the UI receives new data from a Repository,
/// it should re-render to display that new data"
/// (docs.flutter.dev/app-architecture/guide, read 2026-12-23). The store
/// tells which types of record changed ([FhirStore.changes]); each watched
/// provider that read that type reads its own records again, and changes
/// its value only when what it read changed: the type, id, version and
/// last update of each resource its reads returned, in order. A record for
/// another patient reads the same, and nothing redraws.

/// What a watched read sees: the store, and other providers, watched while
/// the provider builds and read when it reads again after a change.
class StoreReading {
  StoreReading._(this.store, this._get);

  /// The store, as the person signed in sees it.
  final FhirStore store;

  final Object? Function(ProviderListenable<Object?>) _get;

  /// [provider]'s value: watched while building, so a change there
  /// builds this again; read when reading again after a store change.
  T get<T>(ProviderListenable<T> provider) => _get(provider) as T;
}

/// Reads one provider's records.
typedef StoreRead<T, A> = Future<T> Function(StoreReading reading, A arg);

/// A provider of records that follows the store: see [watchStore].
class StoreWatch<T, A> extends AsyncNotifier<T> {
  StoreWatch(this.arg, this._read);

  /// The family's argument: the patient's id, for most.
  final A arg;
  final StoreRead<T, A> _read;

  /// What the last read that became the value read, and the types it
  /// read: a change to any other type does not make it read again.
  String? _seen;
  Set<String> _types = const {};

  /// Each build gets a number. A read again started for an earlier build is
  /// dropped when it ends.
  var _build = 0;

  /// While a build's own read runs, the types changes told of; null when
  /// no build is reading. The build cannot know which types matter until
  /// its read ends, so it keeps them all and checks then.
  Set<String>? _toldWhileBuilding;

  /// The build whose read again is running, if any: one at a time per
  /// build, and a change told meanwhile reads once more after it.
  int? _readingFor;
  var _again = false;

  @override
  Future<T> build() async {
    final store = ref.watch(fhirStoreProvider);
    final build = ++_build;
    _again = false;
    final told = _toldWhileBuilding = <String>{};
    // Listen before reading: the store takes its first count when the
    // first listener comes ([FhirStore.changes]), so a write after that
    // count is told, and a write before it is in this read.
    final sub = store.changes.listen((types) {
      if (build != _build) return;
      final building = _toldWhileBuilding;
      if (building != null) {
        building.addAll(types);
      } else if (types.any(_types.contains)) {
        unawaited(_changed(store, build));
      }
    });
    ref.onDispose(sub.cancel);
    try {
      final (value, seen) = await _run(
        StoreReading._(store, (p) => ref.watch<Object?>(p)),
      );
      if (build == _build) {
        _seen = seen.text.toString();
        _types = seen.types;
        // A change to what it read, told while it read: the value it
        // returns may be from before that change, so read again after it.
        if (told.any(seen.types.contains)) unawaited(_changed(store, build));
      }
      return value;
    } finally {
      if (identical(_toldWhileBuilding, told)) _toldWhileBuilding = null;
    }
  }

  Future<void> _changed(FhirStore store, int build) async {
    if (_readingFor == build) {
      _again = true;
      return;
    }
    _readingFor = build;
    _again = false;
    try {
      do {
        _again = false;
        final (value, seen) = await _run(
          StoreReading._(store, (p) => ref.read<Object?>(p)),
        );
        if (!ref.mounted || build != _build) return;
        _types = seen.types;
        final text = seen.text.toString();
        if (text != _seen) {
          _seen = text;
          state = AsyncData(value);
        }
      } while (_again);
    } on Object catch (e, s) {
      if (ref.mounted && build == _build) {
        // Forget what was shown, so the next read that works is shown even
        // if it reads the same as before the failure.
        _seen = null;
        state = AsyncError(e, s);
      }
    } finally {
      if (_readingFor == build) _readingFor = null;
    }
  }

  Future<(T, _Seen)> _run(StoreReading reading) async {
    final seen = _Seen();
    final value = await runZoned(
      () => _read(reading, arg),
      zoneValues: {_readsKey: seen},
    );
    return (value, seen);
  }
}

final Object _readsKey = Object();

/// What one watched read asked for and got.
class _Seen {
  final types = <String>{};
  final text = StringBuffer();
}

/// Called by [FhirStore] as each read starts: the [type] it asks for and
/// [what] it asks. Inside a watched read, they decide which changes make it
/// read again; elsewhere nothing.
void noteRead(String type, String what) {
  final seen = Zone.current[_readsKey];
  if (seen is! _Seen) return;
  seen.types.add(type);
  seen.text.writeln(what);
}

/// Called by [FhirStore] with the resources a read returned. Inside a
/// watched read they decide whether its value changed.
void noteFound(List<Resource> found) {
  final seen = Zone.current[_readsKey];
  if (seen is! _Seen) return;
  for (final r in found) {
    seen.types.add(r.resourceType.toString());
    seen.text.writeln(foundLine(r));
  }
}

/// What a watched read keeps of [r] to tell whether it changed: its type,
/// id, version and time (the store gives each version its number and
/// time), or, without them, the whole resource.
String foundLine(Resource r) {
  final meta = r.meta;
  final version = meta?.versionId?.valueString;
  final updated = meta?.lastUpdated?.valueString;
  return version != null && updated != null
      ? '${r.resourceType}/${r.id?.valueString}/$version/$updated'
      : jsonEncode(r.toJson());
}

/// [noteFound] for [type] resources decoded elsewhere (another isolate:
/// [FhirStore.searchText]), given their [foundLine]s.
void noteFoundLines(String type, List<String> lines) {
  final seen = Zone.current[_readsKey];
  if (seen is! _Seen || lines.isEmpty) return;
  seen.types.add(type);
  lines.forEach(seen.text.writeln);
}

/// A provider of records for each [A], following the store as
/// [StoreWatch] does, released when no screen shows it.
AsyncNotifierProviderFamily<StoreWatch<T, A>, T, A> watchStoreFamily<T, A>(
  StoreRead<T, A> read,
) => AsyncNotifierProvider.autoDispose.family<StoreWatch<T, A>, T, A>(
  (arg) => StoreWatch<T, A>(arg, read),
);

/// A provider of records, following the store as [StoreWatch] does.
AsyncNotifierProvider<StoreWatch<T, void>, T> watchStore<T>(
  Future<T> Function(StoreReading reading) read,
) => AsyncNotifierProvider<StoreWatch<T, void>, T>(
  () => StoreWatch<T, void>(null, (r, _) => read(r)),
);

/// The type of a [watchStoreFamily] provider.
typedef StoreWatchFamily<T, A> =
    AsyncNotifierProviderFamily<StoreWatch<T, A>, T, A>;

/// The type of a [watchStore] provider.
typedef StoreWatchProvider<T> = AsyncNotifierProvider<StoreWatch<T, void>, T>;
