import 'dart:async';

import 'package:farmspot_app/insight_colors.dart';
import 'package:farmspot_app/models/insights.dart';
import 'package:farmspot_app/screens/insights_screen.dart';
import 'package:farmspot_app/screens/search_results_screen.dart';
import 'package:farmspot_app/services/session_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => SessionState.instance.debugSetUser({'USR_IS_SELLER': 1}));
  tearDown(() => SessionState.instance.debugSetUser(null));

  test('the shared chart palette uses the five Coolors swatches', () {
    expect(InsightColors.chartPalette, [
      const Color(0xFFA8D5E2),
      const Color(0xFFF9A620),
      const Color(0xFFFFD449),
      const Color(0xFF548C2F),
      const Color(0xFF104911),
    ]);
  });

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
        searchInterest: {
          'month': 'November',
          'month_key': '2026-11',
          'trending': [
            {'crop': 'Tomato', 'count': 12, 'change': 7},
          ],
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Weekly crop demand'), findsOneWidget);
    expect(find.byKey(const ValueKey('weekly-count-Tomato')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Seasonal outlook'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Seasonal outlook'), findsOneWidget);
    expect(find.text('Most searched crops'), findsNothing);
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
    expect(
      find.text('No crop searches recorded for the latest full week.'),
      findsOneWidget,
    );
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
            {'crop': 'Carrot', 'count': 2, 'change': 1},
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
    final tomato = find.byKey(const ValueKey('weekly-Tomato'));
    final squash = find.byKey(const ValueKey('weekly-Squash'));
    final beans = find.byKey(const ValueKey('weekly-Long green beans'));
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('weekly-count-Tomato')))
          .data,
      '12',
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('weekly-count-Squash')))
          .data,
      '9',
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('weekly-count-Long green beans')),
          )
          .data,
      '4',
    );
    // The most demand sits in the centre, second on the left, third right.
    expect(find.byKey(const ValueKey('weekly-Carrot')), findsNothing);
    final tomatoX = tester.getCenter(tomato).dx;
    expect(tester.getCenter(squash).dx, lessThan(tomatoX));
    expect(tomatoX, lessThan(tester.getCenter(beans).dx));
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps open podium positions visible with one live crop', (
    tester,
  ) async {
    await open(
      tester,
      () async => const InsightsPayload(
        sections: [],
        seasonalTrends: [],
        searchInterest: {
          'trending': [
            {'crop': 'Tomato', 'count': 2, 'change': -6},
          ],
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Show sample podium'), findsNothing);
    expect(find.text('View sample insights'), findsNothing);
    expect(find.byKey(const ValueKey('weekly-Cabbage')), findsNothing);
    final center = find.byKey(const ValueKey('weekly-Tomato'));
    final left = find.byKey(const ValueKey('weekly-empty-2'));
    final right = find.byKey(const ValueKey('weekly-empty-3'));
    expect(tester.getCenter(left).dx, lessThan(tester.getCenter(center).dx));
    expect(
      tester.getCenter(right).dx,
      greaterThan(tester.getCenter(center).dx),
    );
    expect(find.text('No crop ranked'), findsNWidgets(2));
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

  testWidgets('opens listings for the selected seasonal crop', (tester) async {
    await open(
      tester,
      () async => const InsightsPayload(
        sections: [],
        seasonalTrends: [
          SeasonalTrend(
            period: '2026-11',
            title: 'November',
            crops: ['cabbage'],
          ),
        ],
        searchInterest: {
          'month_key': '2026-11',
          'forecast': [
            {'month': 'December 2026'},
          ],
        },
      ),
    );
    await tester.pumpAndSettle();
    final cabbage = find.widgetWithText(FilledButton, 'Cabbage');
    await tester.scrollUntilVisible(cabbage, 120);
    expect(find.text('Search forecast'), findsNothing);
    await Scrollable.ensureVisible(tester.element(cabbage), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(cabbage.hitTestable());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      tester
          .widget<SearchResultsScreen>(find.byType(SearchResultsScreen))
          .query,
      'cabbage',
    );
  });
}
