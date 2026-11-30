import 'dart:async';

import 'package:flutter/material.dart';

class ActivityStatus extends StatefulWidget {
  const ActivityStatus({
    super.key,
    required this.lastSeenAt,
    required this.textColor,
  });

  final DateTime lastSeenAt;
  final Color textColor;

  @override
  State<ActivityStatus> createState() => _ActivityStatusState();
}

class _ActivityStatusState extends State<ActivityStatus> {
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    _scheduleRefresh();
  }

  @override
  void didUpdateWidget(ActivityStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lastSeenAt != widget.lastSeenAt) _scheduleRefresh();
  }

  void _scheduleRefresh() {
    _refresh?.cancel();
    final elapsed = DateTime.now().difference(widget.lastSeenAt);
    final interval = elapsed.inDays >= 1
        ? const Duration(days: 1)
        : elapsed.inHours >= 1
        ? const Duration(hours: 1)
        : const Duration(minutes: 1);
    final delay = elapsed.isNegative
        ? interval - elapsed
        : Duration(
            milliseconds:
                interval.inMilliseconds -
                elapsed.inMilliseconds % interval.inMilliseconds,
          );
    _refresh = Timer(delay, () {
      setState(() {});
      _scheduleRefresh();
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = DateTime.now().difference(widget.lastSeenAt);
    final active = elapsed.inMinutes < 1;
    final (amount, unit) = elapsed.inDays >= 1
        ? (elapsed.inDays, 'day')
        : elapsed.inHours >= 1
        ? (elapsed.inHours, 'hour')
        : (elapsed.inMinutes, 'minute');
    return Wrap(
      spacing: 5,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (active) const Icon(Icons.circle, size: 8, color: Color(0xFF38C66A)),
        Text(
          active
              ? 'Active'
              : 'Active $amount $unit${amount == 1 ? '' : 's'} ago',
          style: TextStyle(color: widget.textColor, fontSize: 12),
        ),
      ],
    );
  }
}
