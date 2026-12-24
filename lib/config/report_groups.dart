/// The reports the Reports tab lists by name, under their headings.
///
/// Shared with [WhereItIs], which tells people where to find a screen.
library;

const kReportGroups = <(String, List<String>)>[
  ('Sales', ['salesBy', 'billingReports', 'abcAnalysis', 'commissions']),
  (
    'Money',
    ['profitLoss', 'dayBook', 'aging', 'taxSummary', 'expenses', 'budgets'],
  ),
  (
    'Stock',
    [
      'stockForecast',
      'deadStock',
      'valuationTrends',
      'damageHistory',
      'priceHistory',
      'stockLedger',
      'transactionHistory',
      'vendorScorecard',
      'dashboard',
    ],
  ),
  ('Who did what', ['activityTimeline', 'auditLog', 'dataHealth']),
];
