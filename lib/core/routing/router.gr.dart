// dart format width=80
// GENERATED CODE - DO NOT MODIFY BY HAND

// **************************************************************************
// AutoRouterGenerator
// **************************************************************************

// ignore_for_file: type=lint
// coverage:ignore-file

// ignore_for_file: no_leading_underscores_for_library_prefixes
import 'package:auto_route/auto_route.dart' as _i13;
import 'package:material_ui/material_ui.dart' as _i14;
import 'package:scarab/features/chart/screens/allergies_screen.dart' as _i1;
import 'package:scarab/features/chart/screens/chart_screen.dart' as _i2;
import 'package:scarab/features/chart/screens/demographics_screen.dart' as _i3;
import 'package:scarab/features/chart/screens/history_screen.dart' as _i4;
import 'package:scarab/features/chart/screens/medicines_screen.dart' as _i5;
import 'package:scarab/features/chart/screens/not_built_screen.dart' as _i6;
import 'package:scarab/features/chart/screens/notes_screen.dart' as _i7;
import 'package:scarab/features/chart/screens/orders_screen.dart' as _i8;
import 'package:scarab/features/chart/screens/overview_screen.dart' as _i9;
import 'package:scarab/features/chart/screens/procedures_screen.dart' as _i11;
import 'package:scarab/features/chart/screens/studies_screen.dart' as _i12;
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart'
    as _i10;

/// generated route for
/// [_i1.AllergiesScreen]
class AllergiesRoute extends _i13.PageRouteInfo<AllergiesRouteArgs> {
  AllergiesRoute({_i14.Key? key, List<_i13.PageRouteInfo>? children})
    : super(
        AllergiesRoute.name,
        args: AllergiesRouteArgs(key: key),
        initialChildren: children,
      );

  static const String name = 'AllergiesRoute';

  static _i13.PageInfo page = _i13.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<AllergiesRouteArgs>(
        orElse: () => AllergiesRouteArgs(),
      );
      return _i1.AllergiesScreen(
        patientId: pathParams.getString('patientId'),
        key: args.key,
      );
    },
  );
}

class AllergiesRouteArgs {
  const AllergiesRouteArgs({this.key});

  final _i14.Key? key;

  @override
  String toString() {
    return 'AllergiesRouteArgs{key: $key}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! AllergiesRouteArgs) return false;
    return key == other.key;
  }

  @override
  int get hashCode => key.hashCode;
}

/// generated route for
/// [_i2.ChartScreen]
class ChartRoute extends _i13.PageRouteInfo<ChartRouteArgs> {
  ChartRoute({
    required String patientId,
    _i14.Key? key,
    List<_i13.PageRouteInfo>? children,
  }) : super(
         ChartRoute.name,
         args: ChartRouteArgs(patientId: patientId, key: key),
         rawPathParams: {'patientId': patientId},
         initialChildren: children,
       );

  static const String name = 'ChartRoute';

  static _i13.PageInfo page = _i13.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<ChartRouteArgs>(
        orElse: () =>
            ChartRouteArgs(patientId: pathParams.getString('patientId')),
      );
      return _i2.ChartScreen(patientId: args.patientId, key: args.key);
    },
  );
}

class ChartRouteArgs {
  const ChartRouteArgs({required this.patientId, this.key});

  final String patientId;

  final _i14.Key? key;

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
/// [_i3.DemographicsScreen]
class DemographicsRoute extends _i13.PageRouteInfo<DemographicsRouteArgs> {
  DemographicsRoute({_i14.Key? key, List<_i13.PageRouteInfo>? children})
    : super(
        DemographicsRoute.name,
        args: DemographicsRouteArgs(key: key),
        initialChildren: children,
      );

  static const String name = 'DemographicsRoute';

  static _i13.PageInfo page = _i13.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<DemographicsRouteArgs>(
        orElse: () => DemographicsRouteArgs(),
      );
      return _i3.DemographicsScreen(
        patientId: pathParams.getString('patientId'),
        key: args.key,
      );
    },
  );
}

class DemographicsRouteArgs {
  const DemographicsRouteArgs({this.key});

  final _i14.Key? key;

  @override
  String toString() {
    return 'DemographicsRouteArgs{key: $key}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! DemographicsRouteArgs) return false;
    return key == other.key;
  }

  @override
  int get hashCode => key.hashCode;
}

/// generated route for
/// [_i4.HistoryScreen]
class HistoryRoute extends _i13.PageRouteInfo<HistoryRouteArgs> {
  HistoryRoute({_i14.Key? key, List<_i13.PageRouteInfo>? children})
    : super(
        HistoryRoute.name,
        args: HistoryRouteArgs(key: key),
        initialChildren: children,
      );

  static const String name = 'HistoryRoute';

  static _i13.PageInfo page = _i13.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<HistoryRouteArgs>(
        orElse: () => HistoryRouteArgs(),
      );
      return _i4.HistoryScreen(
        patientId: pathParams.getString('patientId'),
        key: args.key,
      );
    },
  );
}

class HistoryRouteArgs {
  const HistoryRouteArgs({this.key});

  final _i14.Key? key;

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
/// [_i5.MedicinesScreen]
class MedicinesRoute extends _i13.PageRouteInfo<MedicinesRouteArgs> {
  MedicinesRoute({_i14.Key? key, List<_i13.PageRouteInfo>? children})
    : super(
        MedicinesRoute.name,
        args: MedicinesRouteArgs(key: key),
        initialChildren: children,
      );

  static const String name = 'MedicinesRoute';

  static _i13.PageInfo page = _i13.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<MedicinesRouteArgs>(
        orElse: () => MedicinesRouteArgs(),
      );
      return _i5.MedicinesScreen(
        patientId: pathParams.getString('patientId'),
        key: args.key,
      );
    },
  );
}

class MedicinesRouteArgs {
  const MedicinesRouteArgs({this.key});

  final _i14.Key? key;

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
/// [_i6.NotBuiltScreen]
class NotBuiltRoute extends _i13.PageRouteInfo<NotBuiltRouteArgs> {
  NotBuiltRoute({
    required String section,
    _i14.Key? key,
    List<_i13.PageRouteInfo>? children,
  }) : super(
         NotBuiltRoute.name,
         args: NotBuiltRouteArgs(section: section, key: key),
         rawPathParams: {'section': section},
         initialChildren: children,
       );

  static const String name = 'NotBuiltRoute';

  static _i13.PageInfo page = _i13.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<NotBuiltRouteArgs>(
        orElse: () =>
            NotBuiltRouteArgs(section: pathParams.getString('section')),
      );
      return _i6.NotBuiltScreen(section: args.section, key: args.key);
    },
  );
}

class NotBuiltRouteArgs {
  const NotBuiltRouteArgs({required this.section, this.key});

  final String section;

  final _i14.Key? key;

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
/// [_i7.NotesScreen]
class NotesRoute extends _i13.PageRouteInfo<NotesRouteArgs> {
  NotesRoute({
    String? noteId,
    _i14.Key? key,
    List<_i13.PageRouteInfo>? children,
  }) : super(
         NotesRoute.name,
         args: NotesRouteArgs(noteId: noteId, key: key),
         rawQueryParams: {'note': noteId},
         initialChildren: children,
       );

  static const String name = 'NotesRoute';

  static _i13.PageInfo page = _i13.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final queryParams = data.queryParams;
      final args = data.argsAs<NotesRouteArgs>(
        orElse: () => NotesRouteArgs(noteId: queryParams.optString('note')),
      );
      return _i7.NotesScreen(
        patientId: pathParams.getString('patientId'),
        noteId: args.noteId,
        key: args.key,
      );
    },
  );
}

class NotesRouteArgs {
  const NotesRouteArgs({this.noteId, this.key});

  final String? noteId;

  final _i14.Key? key;

  @override
  String toString() {
    return 'NotesRouteArgs{noteId: $noteId, key: $key}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! NotesRouteArgs) return false;
    return noteId == other.noteId && key == other.key;
  }

  @override
  int get hashCode => noteId.hashCode ^ key.hashCode;
}

/// generated route for
/// [_i8.OrdersScreen]
class OrdersRoute extends _i13.PageRouteInfo<OrdersRouteArgs> {
  OrdersRoute({_i14.Key? key, List<_i13.PageRouteInfo>? children})
    : super(
        OrdersRoute.name,
        args: OrdersRouteArgs(key: key),
        initialChildren: children,
      );

  static const String name = 'OrdersRoute';

  static _i13.PageInfo page = _i13.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<OrdersRouteArgs>(
        orElse: () => OrdersRouteArgs(),
      );
      return _i8.OrdersScreen(
        patientId: pathParams.getString('patientId'),
        key: args.key,
      );
    },
  );
}

class OrdersRouteArgs {
  const OrdersRouteArgs({this.key});

  final _i14.Key? key;

  @override
  String toString() {
    return 'OrdersRouteArgs{key: $key}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! OrdersRouteArgs) return false;
    return key == other.key;
  }

  @override
  int get hashCode => key.hashCode;
}

/// generated route for
/// [_i9.OverviewScreen]
class OverviewRoute extends _i13.PageRouteInfo<OverviewRouteArgs> {
  OverviewRoute({_i14.Key? key, List<_i13.PageRouteInfo>? children})
    : super(
        OverviewRoute.name,
        args: OverviewRouteArgs(key: key),
        initialChildren: children,
      );

  static const String name = 'OverviewRoute';

  static _i13.PageInfo page = _i13.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<OverviewRouteArgs>(
        orElse: () => OverviewRouteArgs(),
      );
      return _i9.OverviewScreen(
        patientId: pathParams.getString('patientId'),
        key: args.key,
      );
    },
  );
}

class OverviewRouteArgs {
  const OverviewRouteArgs({this.key});

  final _i14.Key? key;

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
/// [_i10.PatientListHubScreen]
class PatientListHubRoute extends _i13.PageRouteInfo<void> {
  const PatientListHubRoute({List<_i13.PageRouteInfo>? children})
    : super(PatientListHubRoute.name, initialChildren: children);

  static const String name = 'PatientListHubRoute';

  static _i13.PageInfo page = _i13.PageInfo(
    name,
    builder: (data) {
      return const _i10.PatientListHubScreen();
    },
  );
}

/// generated route for
/// [_i11.ProceduresScreen]
class ProceduresRoute extends _i13.PageRouteInfo<ProceduresRouteArgs> {
  ProceduresRoute({_i14.Key? key, List<_i13.PageRouteInfo>? children})
    : super(
        ProceduresRoute.name,
        args: ProceduresRouteArgs(key: key),
        initialChildren: children,
      );

  static const String name = 'ProceduresRoute';

  static _i13.PageInfo page = _i13.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<ProceduresRouteArgs>(
        orElse: () => ProceduresRouteArgs(),
      );
      return _i11.ProceduresScreen(
        patientId: pathParams.getString('patientId'),
        key: args.key,
      );
    },
  );
}

class ProceduresRouteArgs {
  const ProceduresRouteArgs({this.key});

  final _i14.Key? key;

  @override
  String toString() {
    return 'ProceduresRouteArgs{key: $key}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ProceduresRouteArgs) return false;
    return key == other.key;
  }

  @override
  int get hashCode => key.hashCode;
}

/// generated route for
/// [_i12.StudiesScreen]
class StudiesRoute extends _i13.PageRouteInfo<StudiesRouteArgs> {
  StudiesRoute({
    String section = 'studies',
    _i14.Key? key,
    List<_i13.PageRouteInfo>? children,
  }) : super(
         StudiesRoute.name,
         args: StudiesRouteArgs(section: section, key: key),
         rawPathParams: {'section': section},
         initialChildren: children,
       );

  static const String name = 'StudiesRoute';

  static _i13.PageInfo page = _i13.PageInfo(
    name,
    builder: (data) {
      final pathParams = data.inheritedPathParams;
      final args = data.argsAs<StudiesRouteArgs>(
        orElse: () => StudiesRouteArgs(
          section: pathParams.getString('section', 'studies'),
        ),
      );
      return _i12.StudiesScreen(
        patientId: pathParams.getString('patientId'),
        section: args.section,
        key: args.key,
      );
    },
  );
}

class StudiesRouteArgs {
  const StudiesRouteArgs({this.section = 'studies', this.key});

  final String section;

  final _i14.Key? key;

  @override
  String toString() {
    return 'StudiesRouteArgs{section: $section, key: $key}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! StudiesRouteArgs) return false;
    return section == other.section && key == other.key;
  }

  @override
  int get hashCode => section.hashCode ^ key.hashCode;
}
