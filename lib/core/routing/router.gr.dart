// dart format width=80
// GENERATED CODE - DO NOT MODIFY BY HAND

// **************************************************************************
// AutoRouterGenerator
// **************************************************************************

// ignore_for_file: type=lint
// coverage:ignore-file

// ignore_for_file: no_leading_underscores_for_library_prefixes
import 'package:auto_route/auto_route.dart' as _i7;
import 'package:material_ui/material_ui.dart' as _i8;
import 'package:scarab/features/chart/screens/chart_screen.dart' as _i1;
import 'package:scarab/features/chart/screens/history_screen.dart' as _i2;
import 'package:scarab/features/chart/screens/medicines_screen.dart' as _i3;
import 'package:scarab/features/chart/screens/not_built_screen.dart' as _i4;
import 'package:scarab/features/chart/screens/overview_screen.dart' as _i5;
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart'
    as _i6;

/// generated route for
/// [_i1.ChartScreen]
class ChartRoute extends _i7.PageRouteInfo<ChartRouteArgs> {
  ChartRoute({
    required String patientId,
    _i8.Key? key,
    List<_i7.PageRouteInfo>? children,
  }) : super(
         ChartRoute.name,
         args: ChartRouteArgs(patientId: patientId, key: key),
         rawPathParams: {'patientId': patientId},
         initialChildren: children,
       );

  static const String name = 'ChartRoute';

  static _i7.PageInfo page = _i7.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<ChartRouteArgs>(
        orElse: () =>
            ChartRouteArgs(patientId: pathParams.getString('patientId')),
      );
      return _i1.ChartScreen(patientId: args.patientId, key: args.key);
    },
  );
}

class ChartRouteArgs {
  const ChartRouteArgs({required this.patientId, this.key});

  final String patientId;

  final _i8.Key? key;

  @override
  String toString() {
    return 'ChartRouteArgs{patientId: $patientId, key: $key}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ChartRouteArgs) return false;
    return patientId == other.patientId && key == other.key;
  }

  @override
  int get hashCode => patientId.hashCode ^ key.hashCode;
}

/// generated route for
/// [_i2.HistoryScreen]
class HistoryRoute extends _i7.PageRouteInfo<HistoryRouteArgs> {
  HistoryRoute({_i8.Key? key, List<_i7.PageRouteInfo>? children})
    : super(
        HistoryRoute.name,
        args: HistoryRouteArgs(key: key),
        initialChildren: children,
      );

  static const String name = 'HistoryRoute';

  static _i7.PageInfo page = _i7.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<HistoryRouteArgs>(
        orElse: () => HistoryRouteArgs(),
      );
      return _i2.HistoryScreen(
        patientId: pathParams.getString('patientId'),
        key: args.key,
      );
    },
  );
}

class HistoryRouteArgs {
  const HistoryRouteArgs({this.key});

  final _i8.Key? key;

  @override
  String toString() {
    return 'HistoryRouteArgs{key: $key}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! HistoryRouteArgs) return false;
    return key == other.key;
  }

  @override
  int get hashCode => key.hashCode;
}

/// generated route for
/// [_i3.MedicinesScreen]
class MedicinesRoute extends _i7.PageRouteInfo<MedicinesRouteArgs> {
  MedicinesRoute({_i8.Key? key, List<_i7.PageRouteInfo>? children})
    : super(
        MedicinesRoute.name,
        args: MedicinesRouteArgs(key: key),
        initialChildren: children,
      );

  static const String name = 'MedicinesRoute';

  static _i7.PageInfo page = _i7.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<MedicinesRouteArgs>(
        orElse: () => MedicinesRouteArgs(),
      );
      return _i3.MedicinesScreen(
        patientId: pathParams.getString('patientId'),
        key: args.key,
      );
    },
  );
}

class MedicinesRouteArgs {
  const MedicinesRouteArgs({this.key});

  final _i8.Key? key;

  @override
  String toString() {
    return 'MedicinesRouteArgs{key: $key}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! MedicinesRouteArgs) return false;
    return key == other.key;
  }

  @override
  int get hashCode => key.hashCode;
}

/// generated route for
/// [_i4.NotBuiltScreen]
class NotBuiltRoute extends _i7.PageRouteInfo<NotBuiltRouteArgs> {
  NotBuiltRoute({
    required String section,
    _i8.Key? key,
    List<_i7.PageRouteInfo>? children,
  }) : super(
         NotBuiltRoute.name,
         args: NotBuiltRouteArgs(section: section, key: key),
         rawPathParams: {'section': section},
         initialChildren: children,
       );

  static const String name = 'NotBuiltRoute';

  static _i7.PageInfo page = _i7.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<NotBuiltRouteArgs>(
        orElse: () =>
            NotBuiltRouteArgs(section: pathParams.getString('section')),
      );
      return _i4.NotBuiltScreen(section: args.section, key: args.key);
    },
  );
}

class NotBuiltRouteArgs {
  const NotBuiltRouteArgs({required this.section, this.key});

  final String section;

  final _i8.Key? key;

  @override
  String toString() {
    return 'NotBuiltRouteArgs{section: $section, key: $key}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! NotBuiltRouteArgs) return false;
    return section == other.section && key == other.key;
  }

  @override
  int get hashCode => section.hashCode ^ key.hashCode;
}

/// generated route for
/// [_i5.OverviewScreen]
class OverviewRoute extends _i7.PageRouteInfo<OverviewRouteArgs> {
  OverviewRoute({_i8.Key? key, List<_i7.PageRouteInfo>? children})
    : super(
        OverviewRoute.name,
        args: OverviewRouteArgs(key: key),
        initialChildren: children,
      );

  static const String name = 'OverviewRoute';

  static _i7.PageInfo page = _i7.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<OverviewRouteArgs>(
        orElse: () => OverviewRouteArgs(),
      );
      return _i5.OverviewScreen(
        patientId: pathParams.getString('patientId'),
        key: args.key,
      );
    },
  );
}

class OverviewRouteArgs {
  const OverviewRouteArgs({this.key});

  final _i8.Key? key;

  @override
  String toString() {
    return 'OverviewRouteArgs{key: $key}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! OverviewRouteArgs) return false;
    return key == other.key;
  }

  @override
  int get hashCode => key.hashCode;
}

/// generated route for
/// [_i6.PatientListHubScreen]
class PatientListHubRoute extends _i7.PageRouteInfo<void> {
  const PatientListHubRoute({List<_i7.PageRouteInfo>? children})
    : super(PatientListHubRoute.name, initialChildren: children);

  static const String name = 'PatientListHubRoute';

  static _i7.PageInfo page = _i7.PageInfo(
    name,
    builder: (data) {
      return const _i6.PatientListHubScreen();
    },
  );
}
