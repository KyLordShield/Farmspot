part of 'insights_screen.dart';

const _axisText = TextStyle(color: InsightColors.muted, fontSize: 12);
const _categoryColors = [
  InsightColors.deep,
  InsightColors.green,
  InsightColors.comparison,
];

class _CategoryDonut extends StatelessWidget {
  const _CategoryDonut({required this.entries});
  final List<RankEntry> entries;

  @override
  Widget build(BuildContext context) {
    final counts = entries.map((entry) => math.max(0, entry.value)).toList();
    final total = counts.fold(0, (sum, count) => sum + count);
    if (total == 0) return const SizedBox.shrink();
    return Semantics(
      label: '$total listings across the categories shown',
      child: Center(
        child: SizedBox.square(
          dimension: 174,
          child: CustomPaint(
            painter: _CategoryRing(counts, total),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(26),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        MaterialLocalizations.of(context).formatDecimal(total),
                        style: const TextStyle(
                          color: InsightColors.deep,
                          fontSize: 32,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Text('Listings shown', style: _axisText),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryRing extends CustomPainter {
  const _CategoryRing(this.counts, this.total);

  final List<int> counts;
  final int total;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 19.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    var start = -math.pi / 2;
    for (final (index, count) in counts.indexed) {
      final sweep = count / total * 2 * math.pi;
      final gap = math.min(.045, sweep * .25);
      if (count > 0) {
        canvas.drawArc(
          rect,
          start + gap / 2,
          sweep - gap,
          false,
          Paint()
            ..color = _categoryColors[index % _categoryColors.length]
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke,
        );
      }
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_CategoryRing oldDelegate) => oldDelegate.counts != counts;
}
