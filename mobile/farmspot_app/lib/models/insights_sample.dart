import 'insights.dart';

/// Display-only data for previewing the dashboard when live data is sparse.
const insightsSample = InsightsPayload(
  sections: [
    InsightSection(
      type: 'top_searched',
      title: 'Most searched crops',
      entries: [
        RankEntry(rank: 1, label: 'Tomato', value: 38),
        RankEntry(rank: 2, label: 'Carrots', value: 29),
        RankEntry(rank: 3, label: 'Cabbage', value: 24),
        RankEntry(rank: 4, label: 'Squash', value: 18),
      ],
    ),
    InsightSection(
      type: 'by_category',
      title: 'Listings by category',
      entries: [
        RankEntry(rank: 1, label: 'Vegetables', value: 34),
        RankEntry(rank: 2, label: 'Fruit', value: 14),
        RankEntry(rank: 3, label: 'Herbs', value: 7),
      ],
    ),
  ],
  seasonalTrends: [
    SeasonalTrend(
      period: '2026-11',
      title: 'November',
      crops: ['Cabbage', 'Carrots', 'Tomato', 'Squash'],
    ),
    SeasonalTrend(
      period: '2026-12',
      title: 'December',
      crops: ['Tomato', 'Cabbage'],
    ),
    SeasonalTrend(
      period: '2027-01',
      title: 'January',
      crops: ['Carrots', 'Squash'],
    ),
    SeasonalTrend(
      period: '2027-02',
      title: 'February',
      crops: ['Squash', 'Tomato'],
    ),
  ],
  searchInterest: {
    'is_demo': true,
    'month': 'November',
    'month_key': '2026-11',
    'week_labels': ['Nov 2', 'Nov 9', 'Nov 16'],
    'trending': [
      {
        'crop': 'Tomato',
        'count': 42,
        'change': 10,
        'points': [21, 32, 42],
      },
      {
        'crop': 'Cabbage',
        'count': 31,
        'change': 8,
        'points': [16, 23, 31],
      },
      {
        'crop': 'Carrots',
        'count': 24,
        'change': 3,
        'points': [17, 21, 24],
      },
      {
        'crop': 'Squash',
        'count': 16,
        'change': -4,
        'points': [15, 20, 16],
      },
    ],
    'predictions': [
      {
        'crop': 'Tomato',
        'confidence': 'High',
        'scores': {'trend': 0.17, 'current': 0.32},
        'history': {
          'Jun': 0.14,
          'Jul': 0.22,
          'Aug': 0.16,
          'Sep': 0.27,
          'Oct': 0.24,
          'Nov': 0.32,
        },
      },
      {
        'crop': 'Cabbage',
        'confidence': 'Medium',
        'scores': {'trend': 0.08, 'current': 0.21},
        'history': {
          'Jun': 0.10,
          'Jul': 0.18,
          'Aug': 0.16,
          'Sep': 0.20,
          'Oct': 0.17,
          'Nov': 0.21,
        },
      },
    ],
    'forecast': [
      {
        'month_key': '2026-12',
        'month': 'December 2026',
        'crops': [
          {'crop': 'Tomato'},
          {'crop': 'Cabbage'},
        ],
      },
      {
        'month_key': '2027-01',
        'month': 'January 2027',
        'crops': [
          {'crop': 'Carrots'},
        ],
      },
      {
        'month_key': '2027-02',
        'month': 'February 2027',
        'crops': [
          {'crop': 'Squash'},
        ],
      },
    ],
  },
);
