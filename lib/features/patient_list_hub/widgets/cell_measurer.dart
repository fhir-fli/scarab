import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/patient_facts.dart';

/// Finds the widest of a table column's cells, as laying each one out
/// would (TextPainter, as DataTable's IntrinsicColumnWidth does), without
/// laying out every cell: laying out each cell of 20,000 patients took
/// 29 s on a Pixel 7
/// (tool/timing/patient_list_scale_pixel7_before_2026-12-24.tsv).
///
/// Each cell's width is first estimated from widths kept per style: each
/// character laid out alone, plus, for each pair of neighbouring
/// characters, how much closer or further apart they sit laid out
/// together (kerning: "rt" in Roboto sits further apart, "Yo" closer).
/// Fonts that only kern pairs, as Roboto does, give the laid-out width
/// exactly; the characters' widths alone do not: laid out, a name can be
/// wider than its letters added up (cell_measurer_test, "Fort Fortt").
/// cell_measurer_test checks the estimate against laying out, in Roboto,
/// and the device scale test does so in the phone's own font. Spans that
/// differ only in colour are shaped together, so a pair across them counts
/// (Skia's paragraph shaper joins runs that share a font).
///
/// The cells are laid out widest estimate first, until the next estimate,
/// plus [slack], is no wider than the widest laid out: no cell left can be
/// wider. At most [mostLaidOut] are laid out; past that, the next estimate
/// plus [slack] is taken, which no cell left is wider than. So a column is
/// never narrower than a cell, and a cell never wraps to a line it would
/// not have had.
///
/// The estimates, and the widths laid out, are kept for each patient, so
/// a list searched again, or redrawn, measures only patients new to it.
/// Everything kept is dropped when the text size, style, language,
/// direction or day changes ([CellMeasurer.of]).
class CellMeasurer {
  CellMeasurer._(this._key, this._scaler, this._direction, this._body);

  /// The measurer for these settings: the one kept, while they last.
  factory CellMeasurer.of({
    required TextStyle? body,
    required TextScaler scaler,
    required TextDirection direction,
    required Object depends,
  }) {
    final key = (body, scaler, direction, depends);
    final c = _current;
    if (c != null && c._key == key) return c;
    return _current = CellMeasurer._(key, scaler, direction, body);
  }

  static CellMeasurer? _current;

  /// How many times any measurer has laid text out, for tests that check
  /// work is kept.
  @visibleForTesting
  static int layouts = 0;

  /// How far a laid-out width may stray from its estimate before a cell
  /// is missed: room for a font that shapes beyond pairs.
  static const double slack = 0.5;

  /// The most cells laid out for one column.
  static const int mostLaidOut = 32;

  final Object _key;
  final TextScaler _scaler;
  final TextDirection _direction;
  final TextStyle? _body;

  /// For each style: each character's width alone, and each pair's
  /// adjustment.
  final _alone = <TextStyle?, Map<int, double>>{};
  final _pairs = <TextStyle?, Map<int, double>>{};

  /// By cell id, for each patient: the estimate, and the laid-out width.
  final _estimates = <String, Expando<double>>{};
  final _laidOut = <String, Expando<double>>{};

  /// For each list of hits, with the similar names it was drawn with: the
  /// widest cell of each column. A row opened or closed redraws the table
  /// with the same list, and finds its widths here.
  final _widestOf = Expando<(Object, Map<String, double>)>('column widths');

  double _width(InlineSpan span, TextStyle? style) {
    layouts++;
    final tp = TextPainter(
      text: TextSpan(style: style, children: [span]),
      textDirection: _direction,
      textScaler: _scaler,
    )..layout();
    final w = tp.width;
    tp.dispose();
    return w;
  }

  /// The width of [span] laid out in the body style.
  double exact(InlineSpan span) => _width(span, _body);

  final _kept = <InlineSpan, double>{};

  /// [exact], kept: for what every redraw draws the same, as headings.
  double kept(InlineSpan span) => _kept[span] ??= exact(span);

  /// The widest line of [span], estimated from its characters and their
  /// pairs.
  double estimate(InlineSpan span) {
    var widest = 0.0;
    var line = 0.0;
    int? before;
    TextStyle? beforeStyle;
    void visit(InlineSpan s, TextStyle? inherited) {
      if (s is! TextSpan) {
        before = null;
        return;
      }
      final (style, alone, pairs) = _resolve(inherited, s.style);
      final text = s.text;
      if (text != null) {
        if (before != null && !_sameFont(beforeStyle, style)) before = null;
        for (final c in text.runes) {
          if (c == 0x0A) {
            if (line > widest) widest = line;
            line = 0;
            before = null;
            continue;
          }
          final w = alone[c] ??= _width(
            TextSpan(text: String.fromCharCode(c)),
            style,
          );
          line += w;
          if (before case final b?) {
            // Each a code point below 0x110000: a key that stays exact
            // where ints are doubles (the web).
            final bw = alone[b] ??= _width(
              TextSpan(text: String.fromCharCode(b)),
              style,
            );
            line += pairs[b * 0x110000 + c] ??=
                _width(TextSpan(text: String.fromCharCodes([b, c])), style) -
                bw -
                w;
          }
          before = c;
          beforeStyle = style;
        }
      }
      for (final child in s.children ?? const <InlineSpan>[]) {
        visit(child, style);
      }
    }

    visit(span, _body);
    return line > widest ? line : widest;
  }

  /// [inherited] merged with [own], with that style's kept widths, found
  /// by the two styles' identity: merging, and looking a style up by
  /// value, read every field of it, for each span of each cell: estimating
  /// 20,000 patients' cells took 246 ms with them, 130 ms without (laptop,
  /// profile build, 2026-12-25). The
  /// table makes its styles once a build, so few pairs are seen; the
  /// cache is emptied past [_mostResolved], losing only the merges.
  (TextStyle?, Map<int, double>, Map<int, double>) _resolve(
    TextStyle? inherited,
    TextStyle? own,
  ) {
    final byOwn = _resolved[inherited] ??= HashMap.identity();
    if (byOwn[own] case final r?) return r;
    if (_resolvedCount >= _mostResolved) {
      _resolved.clear();
      _resolvedCount = 0;
      return _resolve(inherited, own);
    }
    final style = inherited?.merge(own) ?? own;
    _resolvedCount++;
    return byOwn[own] = (
      style,
      _alone[style] ??= {},
      _pairs[style] ??= {},
    );
  }

  final _resolved =
      HashMap<
        TextStyle?,
        HashMap<TextStyle?, (TextStyle?, Map<int, double>, Map<int, double>)>
      >.identity();
  var _resolvedCount = 0;
  static const _mostResolved = 256;

  /// Whether text in [a] and [b] is shaped as one run: everything that
  /// picks or sizes the glyphs the same (Skia TextStyle kFont), whatever
  /// the colour.
  static bool _sameFont(TextStyle? a, TextStyle? b) =>
      identical(a, b) ||
      a?.fontFamily == b?.fontFamily &&
          listEquals(a?.fontFamilyFallback, b?.fontFamilyFallback) &&
          a?.fontSize == b?.fontSize &&
          a?.fontWeight == b?.fontWeight &&
          a?.fontStyle == b?.fontStyle &&
          a?.letterSpacing == b?.letterSpacing &&
          a?.wordSpacing == b?.wordSpacing &&
          a?.height == b?.height &&
          a?.leadingDistribution == b?.leadingDistribution &&
          a?.locale == b?.locale &&
          listEquals(a?.fontFeatures, b?.fontFeatures) &&
          listEquals(a?.fontVariations, b?.fontVariations);

  /// The widest cell of column [column] in [hits], each [cell] named by
  /// [id]; [similar] is what the cells were drawn with.
  double widest(
    List<SearchHit> hits,
    Object similar,
    String column,
    String Function(PatientFacts) id,
    InlineSpan Function(PatientFacts) cell,
  ) {
    var kept = _widestOf[hits];
    if (kept == null || !identical(kept.$1, similar)) {
      _widestOf[hits] = kept = (similar, <String, double>{});
    }
    return kept.$2[column] ??= _widest(hits, id, cell);
  }

  double _widest(
    List<SearchHit> hits,
    String Function(PatientFacts) id,
    InlineSpan Function(PatientFacts) cell,
  ) {
    if (hits.isEmpty) return 0;
    double laid(PatientFacts p) {
      final cellId = id(p);
      return (_laidOut[cellId] ??= Expando())[p] ??= exact(cell(p));
    }

    // Each cell's estimate, and which is widest.
    final guesses = Float64List(hits.length);
    var top = 0;
    for (var i = 0; i < hits.length; i++) {
      final p = hits[i].patient;
      final g = guesses[i] = (_estimates[id(p)] ??= Expando())[p] ??= estimate(
        cell(p),
      );
      if (g > guesses[top]) top = i;
    }
    // The widest estimate laid out; then, widest estimate first, only the
    // cells that could still be wider than it. Sorting every cell, and a
    // map per patient, held opening the Patients table with 20,000 for
    // 448 ms; this, 355 ms (laptop, profile build, 2026-12-25).
    var widest = laid(hits[top].patient);
    final rest = [
      for (var i = 0; i < hits.length; i++)
        if (i != top && guesses[i] + slack > widest) i,
    ]..sort((a, b) => guesses[b].compareTo(guesses[a]));
    var laidCount = 1;
    for (final i in rest) {
      final guess = guesses[i];
      if (guess + slack <= widest) break;
      if (laidCount == mostLaidOut) {
        return guess + slack > widest ? guess + slack : widest;
      }
      final w = laid(hits[i].patient);
      laidCount++;
      if (w > widest) widest = w;
    }
    return widest;
  }
}
