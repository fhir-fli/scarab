// dart format width=80
// GENERATED CODE - DO NOT MODIFY BY HAND

// **************************************************************************
// AutoRouterGenerator
// **************************************************************************

// ignore_for_file: type=lint
// coverage:ignore-file

// ignore_for_file: no_leading_underscores_for_library_prefixes
import 'package:auto_route/auto_route.dart' as _i9;
import 'package:flutter/material.dart' as _i10;
import 'package:scarab/features/allergies/screens/allergy_list_screen.dart'
    as _i1;
import 'package:scarab/features/medications/screens/medication_list_screen.dart'
    as _i2;
import 'package:scarab/features/notes/screens/notes_list_screen.dart' as _i3;
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart'
    as _i4;
import 'package:scarab/features/patient_summary/screens/patient_shell_screen.dart'
    as _i5;
import 'package:scarab/features/patient_summary/screens/patient_summary_screen.dart'
    as _i6;
import 'package:scarab/features/problems/screens/problem_list_screen.dart'
    as _i7;
import 'package:scarab/features/vitals/screens/vitals_screen.dart' as _i8;

/// generated route for
/// [_i1.AllergyListScreen]
class AllergyListRoute extends _i9.PageRouteInfo<void> {
  const AllergyListRoute({List<_i9.PageRouteInfo>? children})
    : super(AllergyListRoute.name, initialChildren: children);

  static const String name = 'AllergyListRoute';

  static _i9.PageInfo page = _i9.PageInfo(
    name,
    builder: (data) {
      return const _i1.AllergyListScreen();
    },
  );
}

/// generated route for
/// [_i2.MedicationListScreen]
class MedicationListRoute extends _i9.PageRouteInfo<void> {
  const MedicationListRoute({List<_i9.PageRouteInfo>? children})
    : super(MedicationListRoute.name, initialChildren: children);

  static const String name = 'MedicationListRoute';

  static _i9.PageInfo page = _i9.PageInfo(
    name,
    builder: (data) {
      return const _i2.MedicationListScreen();
    },
  );
}

/// generated route for
/// [_i3.NotesListScreen]
class NotesListRoute extends _i9.PageRouteInfo<void> {
  const NotesListRoute({List<_i9.PageRouteInfo>? children})
    : super(NotesListRoute.name, initialChildren: children);

  static const String name = 'NotesListRoute';

  static _i9.PageInfo page = _i9.PageInfo(
    name,
    builder: (data) {
      return const _i3.NotesListScreen();
    },
  );
}

/// generated route for
/// [_i4.PatientListHubScreen]
class PatientListHubRoute extends _i9.PageRouteInfo<void> {
  const PatientListHubRoute({List<_i9.PageRouteInfo>? children})
    : super(PatientListHubRoute.name, initialChildren: children);

  static const String name = 'PatientListHubRoute';

  static _i9.PageInfo page = _i9.PageInfo(
    name,
    builder: (data) {
      return const _i4.PatientListHubScreen();
    },
  );
}

/// generated route for
/// [_i5.PatientShellScreen]
class PatientShellRoute extends _i9.PageRouteInfo<PatientShellRouteArgs> {
  PatientShellRoute({
    required String patientId,
    _i10.Key? key,
    List<_i9.PageRouteInfo>? children,
  }) : super(
         PatientShellRoute.name,
         args: PatientShellRouteArgs(patientId: patientId, key: key),
         rawPathParams: {'patientId': patientId},
         initialChildren: children,
       );

  static const String name = 'PatientShellRoute';

  static _i9.PageInfo page = _i9.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<PatientShellRouteArgs>(
        orElse: () =>
            PatientShellRouteArgs(patientId: pathParams.getString('patientId')),
      );
      return _i5.PatientShellScreen(patientId: args.patientId, key: args.key);
    },
  );
}

class PatientShellRouteArgs {
  const PatientShellRouteArgs({required this.patientId, this.key});

  final String patientId;

  final _i10.Key? key;

  @override
  String toString() {
    return 'PatientShellRouteArgs{patientId: $patientId, key: $key}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PatientShellRouteArgs) return false;
    return patientId == other.patientId && key == other.key;
  }

  @override
  int get hashCode => patientId.hashCode ^ key.hashCode;
}

/// generated route for
/// [_i6.PatientSummaryScreen]
class PatientSummaryRoute extends _i9.PageRouteInfo<void> {
  const PatientSummaryRoute({List<_i9.PageRouteInfo>? children})
    : super(PatientSummaryRoute.name, initialChildren: children);

  static const String name = 'PatientSummaryRoute';

  static _i9.PageInfo page = _i9.PageInfo(
    name,
    builder: (data) {
      return const _i6.PatientSummaryScreen();
    },
  );
}

/// generated route for
/// [_i7.ProblemListScreen]
class ProblemListRoute extends _i9.PageRouteInfo<void> {
  const ProblemListRoute({List<_i9.PageRouteInfo>? children})
    : super(ProblemListRoute.name, initialChildren: children);

  static const String name = 'ProblemListRoute';

  static _i9.PageInfo page = _i9.PageInfo(
    name,
    builder: (data) {
      return const _i7.ProblemListScreen();
    },
  );
}

/// generated route for
/// [_i8.VitalsScreen]
class VitalsRoute extends _i9.PageRouteInfo<void> {
  const VitalsRoute({List<_i9.PageRouteInfo>? children})
    : super(VitalsRoute.name, initialChildren: children);

  static const String name = 'VitalsRoute';

  static _i9.PageInfo page = _i9.PageInfo(
    name,
    builder: (data) {
      return const _i8.VitalsScreen();
    },
  );
}
