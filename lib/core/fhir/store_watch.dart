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

  /// Each build gets a number; a read again that a build overtook is
  /// dropped.
  var _build = 0;
  var _reading = false;
  var _again = false;

  @override
  Future<T> build() async {
    final store = ref.watch(fhirStoreProvider);
    final build = ++_build;
    _again = false;
    final sub = store.changes.listen((types) {
      if (types.any(_types.contains)) unawaited(_changed(store, build));
    });
    ref.onDispose(sub.cancel);
    final (value, seen) = await _run(
      StoreReading._(store, (p) => ref.watch<Object?>(p)),
    );
    _seen = seen.text.toString();
    _types = seen.types;
    return value;
  }

  Future<void> _changed(FhirStore store, int build) async {
    if (_reading) {
      _again = true;
      return;
    }
    _reading = true;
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
      if (ref.mounted && build == _build) state = AsyncError(e, s);
    } finally {
      _reading = false;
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
    final type = r.resourceType.toString();
    seen.types.add(type);
    final meta = r.meta;
    final version = meta?.versionId?.valueString;
    final updated = meta?.lastUpdated?.valueString;
    // The store gives each version its number and time; a resource
    // without them is compared whole.
    seen.text.writeln(
      version != null && updated != null
          ? '$type/${r.id?.valueString}/$version/$updated'
          : jsonEncode(r.toJson()),
    );
  }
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
