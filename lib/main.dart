import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/app.dart';
import 'package:scarab/core/fhir/device_store.dart';
import 'package:scarab/shared/providers/store_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await openDeviceStore();
  runApp(
    ProviderScope(
      overrides: [fhirStoreProvider.overrideWithValue(store)],
      child: const ScarabApp(),
    ),
  );
}
