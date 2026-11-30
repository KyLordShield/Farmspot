part of 'insights_screen.dart';

const _axisText = TextStyle(color: InsightColors.muted, fontSize: 12);

Color _onPalette(Color color) =>
    color.computeLuminance() < .179 ? Colors.white : Colors.black;

/// The weekly demand showcase: the most-searched crop sits in the middle on
/// the tallest podium, with the second and third most-searched flanking it.
class _WeeklyPodium extends StatelessWidget {
  const _WeeklyPodium({required this.entries});

  final List<Map<String, dynamic>> entries;

  @override
  Widget build(BuildContext context) {
    final ranked = [...entries]
      ..sort((a, b) {
        final byCount = (b['count'] as int? ?? 0).compareTo(
          a['count'] as int? ?? 0,
        );
        if (byCount != 0) return byCount;
        return (b['change'] as int? ?? 0).compareTo(a['change'] as int? ?? 0);
      });
    final top = ranked.take(3).toList();

    Widget slot(int rank, Color color, double height) {
      final entry = rank <= top.length ? top[rank - 1] : null;
      return Expanded(
        child: _PodiumColumn(
          key: ValueKey('weekly-${entry?['crop'] ?? 'empty-$rank'}'),
          rank: rank,
          label: entry == null ? null : _displayLabel(entry['crop'] as String),
          count: entry?['count'] as int? ?? 0,
          change: entry?['change'] as int? ?? 0,
          color: color,
          height: height,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            slot(2, InsightColors.olive, 100),
            slot(1, InsightColors.gold, 138),
            slot(3, InsightColors.orange, 100),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'Compared with the previous full week',
          textAlign: TextAlign.center,
          style: _axisText,
        ),
      ],
    );
  }
}

class _PodiumColumn extends StatelessWidget {
  const _PodiumColumn({
    super.key,
    required this.rank,
    required this.label,
    required this.count,
    required this.change,
    required this.color,
    required this.height,
  });

  final int rank;
  final String? label;
  final int count;
  final int change;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final crop = label;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .13),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            crop == null ? Icons.remove_rounded : cropIconForCrop(crop, null),
            color: InsightColors.olive,
            size: 22,
          ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Text(
            crop ?? 'No crop ranked',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: InsightColors.ink,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (crop != null) ...[
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              MaterialLocalizations.of(context).formatDecimal(count),
              key: ValueKey('weekly-count-$crop'),
              semanticsLabel: '$count ${count == 1 ? 'searcher' : 'searchers'}',
              style: const TextStyle(
                color: InsightColors.ink,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Text(count == 1 ? 'searcher' : 'searchers', style: _axisText),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: _ChangeBadge(change: change),
          ),
        ],
        const SizedBox(height: 8),
        ClipPath(
          clipper: const _PodiumTop(),
          child: Container(
            height: 12,
            color: Color.lerp(color, Colors.white, .35),
          ),
        ),
        Container(
          height: height,
          width: double.infinity,
          padding: const EdgeInsets.only(top: 6),
          decoration: BoxDecoration(
            border: Border.all(color: Colors.white.withValues(alpha: .55)),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [color, color.withValues(alpha: 0)],
            ),
          ),
          child: Align(
            alignment: Alignment.topCenter,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$rank',
                semanticsLabel: 'Rank $rank',
                style: TextStyle(
                  color: _onPalette(color),
                  fontSize: rank == 1 ? 38 : 32,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PodiumTop extends CustomClipper<Path> {
  const _PodiumTop();

  @override
  Path getClip(Size size) => Path()
    ..moveTo(0, size.height)
    ..lineTo(7, 0)
    ..lineTo(size.width - 7, 0)
    ..lineTo(size.width, size.height)
    ..close();

  @override
  bool shouldReclip(_PodiumTop oldClipper) => false;
}

class _ChangeBadge extends StatelessWidget {
  const _ChangeBadge({required this.change});

  final int change;

  @override
  Widget build(BuildContext context) {
    if (change == 0) {
      return Text(
        'No change',
        style: _axisText.copyWith(fontSize: 10),
        maxLines: 1,
      );
    }
    final up = change > 0;
    final color = up ? InsightColors.olive : InsightColors.red;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            up ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
            size: 11,
            color: color,
          ),
          Text(
            '${change.abs()}',
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Search outlook for the month as a doughnut, with a tappable legend that
/// opens the same evidence sheet as before.
class _PredictionDonut extends StatelessWidget {
  const _PredictionDonut({
    required this.rows,
    required this.month,
    required this.onPick,
  });

  final List<Map<String, dynamic>> rows;
  final String month;
  final ValueChanged<Map<String, dynamic>> onPick;

  @override
  Widget build(BuildContext context) {
    final raw = [for (final row in rows) _predictionWeight(row)];
    final rawTotal = raw.fold<double>(0, (sum, value) => sum + value);
    final weights = rawTotal > 0 ? raw : List<double>.filled(rows.length, 1);
    final total = rawTotal > 0 ? rawTotal : rows.length.toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Semantics(
            label:
                'Search outlook for $month: '
                '${[for (final (index, row) in rows.indexed) '${_displayLabel(row['crop'] as String)} '
                      '${(weights[index] / total * 100).round()} percent'].join(', ')}',
            child: SizedBox.square(
              dimension: 188,
              child: CustomPaint(
                painter: _PredictionRing(weights: weights, total: total),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(36),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            month,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: InsightColors.ink,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Text('outlook', style: _axisText),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        for (final (index, row) in rows.indexed) ...[
          if (index > 0) const Divider(height: 1, color: InsightColors.line),
          _PredictionRow(
            row: row,
            color: InsightColors.chartPalette[index],
            percent: weights[index] / total,
            onTap: () => onPick(row),
          ),
        ],
      ],
    );
  }
}

double _predictionWeight(Map<String, dynamic> row) {
  final scores = row['scores'];
  if (scores is Map) {
    final current = scores['current'];
    if (current is num && current > 0) return current.toDouble();
  }
  return 0;
}

class _PredictionRing extends CustomPainter {
  const _PredictionRing({required this.weights, required this.total});

  final List<double> weights;
  final double total;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 22.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    var start = -math.pi / 2;
    for (final (index, weight) in weights.indexed) {
      final sweep = weight / total * 2 * math.pi;
      final gap = math.min(.05, sweep * .3);
      if (weight > 0) {
        canvas.drawArc(
          rect,
          start + gap / 2,
          sweep - gap,
          false,
          Paint()
            ..color = InsightColors.chartPalette[index]
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke,
        );
      }
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_PredictionRing oldDelegate) =>
      oldDelegate.weights != weights || oldDelegate.total != total;
}

class _PredictionRow extends StatelessWidget {
  const _PredictionRow({
    required this.row,
    required this.color,
    required this.percent,
    required this.onTap,
  });

  final Map<String, dynamic> row;
  final Color color;
  final double percent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (trend, trendColor) = _trendOf(row);
    final confidence = row['confidence'] as String?;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Container(
                width: 11,
                height: 11,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _displayLabel(row['crop'] as String),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: InsightColors.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          trend == 'Rising'
                              ? Icons.trending_up_rounded
                              : trend == 'Falling'
                              ? Icons.trending_down_rounded
                              : Icons.trending_flat_rounded,
                          size: 14,
                          color: trendColor,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            trend,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: trendColor,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${(percent * 100).round()}%',
                    style: const TextStyle(
                      color: InsightColors.ink,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (confidence != null && confidence.isNotEmpty)
                    Text(confidence, style: _axisText.copyWith(fontSize: 11)),
                ],
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: InsightColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

(String, Color) _trendOf(Map<String, dynamic> row) {
  final scores = row['scores'];
  final change = scores is Map && scores['trend'] is num
      ? (scores['trend'] as num).toDouble()
      : 0.0;
  if (change > 0.000001) return ('Rising', InsightColors.olive);
  if (change < -0.000001) return ('Falling', InsightColors.red);
  return ('Steady', InsightColors.muted);
}

/// Palette-driven breakdown used by "Listings by category".
class _CategoryBreakdown extends StatelessWidget {
  const _CategoryBreakdown({required this.entries});

  final List<RankEntry> entries;

  @override
  Widget build(BuildContext context) {
    final total = entries.fold<int>(
      0,
      (sum, entry) => sum + math.max(0, entry.value),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final twoUp =
            entries.length > 1 &&
            constraints.maxWidth >= 260 &&
            MediaQuery.textScalerOf(context).scale(14) <= 20;
        final width = twoUp
            ? (constraints.maxWidth - 10) / 2
            : constraints.maxWidth;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  MaterialLocalizations.of(context).formatDecimal(total),
                  style: const TextStyle(
                    color: InsightColors.olive,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    height: 1,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    total == 1 ? 'active listing' : 'active listings',
                    style: const TextStyle(
                      color: InsightColors.muted,
                      fontSize: 13,
                    ),
                  ),
                ),
                Text(
                  '${entries.length} ${entries.length == 1 ? 'category' : 'categories'}',
                  style: _axisText.copyWith(fontSize: 11),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _CategorySummaryBar(entries: entries),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final (index, entry) in entries.indexed)
                  SizedBox(
                    width: width,
                    child: _CategoryTile(
                      entry: entry,
                      index: index,
                      total: total,
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _CategorySummaryBar extends StatelessWidget {
  const _CategorySummaryBar({required this.entries});

  final List<RankEntry> entries;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Category share of active listings',
    child: SizedBox(
      height: 13,
      child: Row(
        children: [
          for (final (index, entry) in entries.indexed) ...[
            if (index > 0) const SizedBox(width: 4),
            Expanded(
              flex: math.max(1, entry.value),
              child: Container(
                decoration: BoxDecoration(
                  color: InsightColors.chartPalette[index].withValues(
                    alpha: entry.value > 0 ? 1 : .3,
                  ),
                  borderRadius: BorderRadius.circular(7),
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.entry,
    required this.index,
    required this.total,
  });

  final RankEntry entry;
  final int index;
  final int total;

  @override
  Widget build(BuildContext context) {
    final color = InsightColors.chartPalette[index];
    final onColor = _onPalette(color);
    final percent = total > 0 ? (entry.value / total * 100).round() : 0;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: .22),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: onColor.withValues(alpha: .18),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  _categoryIcon(entry.label),
                  size: 17,
                  color: onColor,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: onColor.withValues(alpha: .18),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '$percent%',
                  style: TextStyle(
                    color: onColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _displayLabel(entry.label),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: onColor,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${entry.value} ${entry.value == 1 ? 'listing' : 'listings'}',
            style: TextStyle(
              color: onColor.withValues(alpha: .82),
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }
}

IconData _categoryIcon(String label) {
  final key = label.toLowerCase();
  if (key.contains('herb')) return Icons.spa_rounded;
  if (key.contains('fruit')) return Icons.local_florist_rounded;
  if (key.contains('grain') || key.contains('rice')) {
    return Icons.grain_rounded;
  }
  if (key.contains('root') || key.contains('tuber')) {
    return Icons.grass_rounded;
  }
  if (key.contains('vegetable') || key.contains('veg')) {
    return Icons.eco_rounded;
  }
  if (key.contains('tree') || key.contains('plantation')) {
    return Icons.park_rounded;
  }
  return Icons.category_rounded;
}
