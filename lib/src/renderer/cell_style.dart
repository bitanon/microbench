part of 'renderer.dart';

/// How a Markdown or HTML cell shows its ranking.
class CellStyle {
  /// Creates a style. Pass `barWidth: 0` to hide the bars.
  const CellStyle({
    this.barWidth = 16,
    this.barFilled = '█',
    this.barEmpty = '░',
    this.bestMark = '🌟',
    this.fasterMark = '🔺',
    this.slowerMark = '🔻',
    this.similarMark = '≈',
    this.ratios = true,
  });

  /// The default style with emoji as HTML entities, for HTML output.
  static const html = CellStyle(
    bestMark: '&#127775;',
    fasterMark: '&#128314;',
    slowerMark: '&#128315;',
    similarMark: '&#8776;',
  );

  /// Characters in a bar; 0 hides the bars.
  final int barWidth;

  /// The character for the filled part of a bar.
  final String barFilled;

  /// The character for the empty part of a bar.
  final String barEmpty;

  /// Marks the best cell of a column within its group.
  final String bestMark;

  /// Precedes the ratio of a cell faster than the baseline.
  final String fasterMark;

  /// Precedes the ratio of a cell slower than the baseline.
  final String slowerMark;

  /// Replaces the ratio of a cell whose difference from the baseline is not
  /// significant.
  final String similarMark;

  /// Whether non-baseline cells show their ratio to the baseline.
  final bool ratios;

  /// A bar of [barWidth] characters, filled in proportion to the cell's
  /// score against the best. A measured cell always fills at least one.
  String bar(ComparisonCell cell) {
    var filled = (cell.fraction * barWidth).round();
    if (filled < 1) filled = 1;
    if (filled > barWidth) filled = barWidth;
    return barFilled * filled + barEmpty * (barWidth - filled);
  }

  /// The ratio to the baseline with its mark, such as `🔻2.5x`, or
  /// [similarMark] when the difference is not significant; otherwise
  /// [bestMark] for the best cell; otherwise empty.
  String marks(ComparisonCell cell) {
    final ratio = cell.ratio;
    if (ratios && ratio != null && ratio > 0) {
      if (cell.isSimilar) return similarMark;
      final faster = ratio >= 1;
      final text = formatDecimal(faster ? ratio : 1 / ratio);
      if (text != '1') return '${faster ? fasterMark : slowerMark}${text}x';
    }
    return cell.isBest ? bestMark : '';
  }
}
