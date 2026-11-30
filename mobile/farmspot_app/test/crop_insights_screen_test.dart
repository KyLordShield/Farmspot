import 'dart:async';

import 'package:farmspot_app/models/insights.dart';
import 'package:farmspot_app/screens/insights_screen.dart';
import 'package:farmspot_app/services/session_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => SessionState.instance.debugSetUser({'USR_IS_SELLER': 1}));
  tearDown(() => SessionState.instance.debugSetUser(null));

  const empty = InsightsPayload(
    sections: [],
    seasonalTrends: [],
    searchInterest: {'month': 'November', 'month_key': '2026-11'},
  );

  Future<void> open(
    WidgetTester tester,
    Future<InsightsPayload> Function() load,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(2),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: InsightsScreen(loadInsights: load),
      ),
    );
  }

  testWidgets('buyer view keeps shared cards and hides farmer-only insights', (
    tester,
  ) async {
    SessionState.instance.setSellerFlag(false);
    await open(
      tester,
      () async => const InsightsPayload(
        sections: [
          InsightSection(
            type: 'top_searched',
            title: 'Top Searched',
            entries: [
              RankEntry(rank: 1, label: 'Tomato', value: 20),
              RankEntry(rank: 2, label: 'Squash', value: 5),
            ],
          ),
          InsightSection(
            type: 'by_category',
            title: 'Listings by category',
            entries: [],
          ),
        ],
        seasonalTrends: [],
        searchInterest: {'month': 'November', 'month_key': '2026-11'},
      ),
    );
    await tester.pumpAndSettle();
    final popular = find.text('Most searched crops');
    await tester.scrollUntilVisible(popular, 130);
    expect(popular, findsOneWidget);
    await tester.scrollUntilVisible(find.text('5 searches'), 130);
    expect(
      tester
          .widgetList<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator),
          )
          .map((bar) => bar.value),
      [1.0, 0.25],
    );
    expect(find.byKey(const ValueKey('by_category')), findsNothing);
    expect(find.text('Predicted for this month'), findsNothing);
  });

  testWidgets('shows loading then empty data at 360 px with large text', (
    tester,
  ) async {
    final result = Completer<InsightsPayload>();
    await open(tester, () => result.future);
    expect(find.text('Loading crop insights…'), findsOneWidget);
    result.complete(empty);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Predicted for this month'), 130);
    expect(find.text('Predicted for this month'), findsOneWidget);
    expect(find.textContaining('Not enough data'), findsOneWidget);
  });

  testWidgets('weekly chart keeps the exact totals readable with large text', (
    tester,
  ) async {
    await open(
      tester,
      () async => const InsightsPayload(
        sections: [],
        seasonalTrends: [],
        searchInterest: {
          'trending': [
            {'crop': 'Tomato', 'count': 12, 'change': 7},
            {'crop': 'Long green beans', 'count': 4, 'change': -2},
            {'crop': 'Squash', 'count': 9, 'change': 9},
          ],
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Weekly crop demand'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Weekly crop demand'), findsOneWidget);
    expect(find.text('Earlier week'), findsOneWidget);
    expect(find.text('Latest week'), findsOneWidget);
    final tomato = find.byKey(const ValueKey('weekly-Tomato'));
    expect(
      find.descendant(of: tomato, matching: find.text('5')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tomato, matching: find.text('12')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty live data can be previewed with labeled sample data', (
    tester,
  ) async {
    await open(tester, () async => empty);
    await tester.pumpAndSettle();
    await tester.tap(find.text('View sample insights'));
    await tester.pumpAndSettle();
    expect(find.text('Sample data'), findsOneWidget);
    expect(find.byKey(const ValueKey('weekly-Tomato')), findsOneWidget);
    expect(find.byKey(const ValueKey('weekly-Cabbage')), findsOneWidget);
    expect(find.text('People who searched last full week'), findsNothing);
    await tester.tap(find.text('Show live insights'));
    await tester.pumpAndSettle();
    expect(find.text('Sample data'), findsNothing);
    expect(find.text('View sample insights'), findsOneWidget);
  });

  testWidgets('shows a friendly error and retries', (tester) async {
    var attempts = 0;
    await open(tester, () async {
      if (++attempts == 1) throw StateError('offline');
      return empty;
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('Check your connection'), findsOneWidget);
    final retry = find.text('Retry');
    await Scrollable.ensureVisible(tester.element(retry));
    await tester.pumpAndSettle();
    await tester.tap(retry.hitTestable());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Predicted for this month'), 130);
    expect(find.text('Predicted for this month'), findsOneWidget);
  });

  testWidgets('opens the evidence sheet for a long literal crop name', (
    tester,
  ) async {
    const name = '<b>Very long Philippine crop name with multiple words</b>';
    await open(
      tester,
      () async => const InsightsPayload(
        sections: [],
        seasonalTrends: [],
        searchInterest: {
          'month': 'November',
          'month_key': '2026-11',
          'predictions': [
            {
              'crop': name,
              'label': 'Likely seasonal',
              'confidence': 'Medium',
              'scores': {'trend': 0.1, 'current': 0.2},
              'reason': 'Search interest has risen recently.',
              'based_on': ['Nov 2025', 'last 30 days'],
              'history': {'October': 0.1, 'November': 0.2},
            },
          ],
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.binding.setSurfaceSize(const Size(360, 1400));
    final crop = find.text(name);
    await tester.pumpAndSettle();
    expect(crop, findsOneWidget);
    expect(find.text('Rising'), findsOneWidget);
    await Scrollable.ensureVisible(tester.element(crop), alignment: .1);
    await tester.pumpAndSettle();
    await tester.tap(crop.hitTestable());
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget);
    final scrollable = find.descendant(
      of: sheet,
      matching: find.byType(Scrollable),
    );
    final evidence = find.text('Past searches by month');
    await tester.scrollUntilVisible(evidence, 220, scrollable: scrollable);
    expect(evidence, findsOneWidget);
  });

  testWidgets('switches forecast months and explains missing history', (
    tester,
  ) async {
    await open(
      tester,
      () async => const InsightsPayload(
        sections: [],
        seasonalTrends: [],
        searchInterest: {
          'forecast': [
            {
              'month_key': '2026-12',
              'month': 'December 2026',
              'based_on': ['Dec 2025', 'Dec 2024'],
              'crops': [
                {'crop': 'Tomato'},
              ],
            },
            {
              'month_key': '2027-01',
              'month': 'January 2027',
              'based_on': [],
              'crops': [],
            },
          ],
        },
      ),
    );
    await tester.pumpAndSettle();
    final january = find.widgetWithText(ChoiceChip, 'Jan');
    await tester.scrollUntilVisible(january, 120);
    await Scrollable.ensureVisible(tester.element(january), alignment: .1);
    await tester.pumpAndSettle();
    expect(find.text('Tomato'), findsOneWidget);
    await tester.tap(january.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Tomato'), findsNothing);
    expect(find.textContaining('Too few past searches'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
