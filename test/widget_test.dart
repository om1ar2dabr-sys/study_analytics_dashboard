import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:study_analytics_dashboard/analytics_models_and_stores.dart';
import 'package:study_analytics_dashboard/main.dart';

void main() {
  testWidgets('Study dashboard renders metrics and adds 15 minutes', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = StudyAnalyticsStore(prefs: prefs);

    await tester.pumpWidget(StudyAnalyticsApp(store: store));
    await tester.pumpAndSettle();

    expect(find.text('لوحة تحليلات المذاكرة'), findsOneWidget);
    expect(find.text('الرياضيات'), findsOneWidget);
    expect(find.text('75 / 90 دقيقة'), findsOneWidget);

    await tester.tap(find.text('+15 د').first);
    await tester.pumpAndSettle();

    expect(find.text('90 / 90 دقيقة'), findsOneWidget);
  });
}
