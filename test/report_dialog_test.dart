import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flux_ai/core/reporting.dart';
import 'package:flux_ai/report_dialog.dart';

class TestReporting extends Reporting {
  TestReporting() : super('https://reports.example.invalid/submit');

  final submissions = <(ReportReason, String)>[];

  @override
  Future<void> send(ReportReason reason, String excerpt) async {
    submissions.add((reason, excerpt));
    if (submissions.length == 1) throw const HttpException('Unavailable');
  }
}

void main() {
  testWidgets(
    'a report requires consent and keeps the edited excerpt on failure',
    (tester) async {
      final reporting = TestReporting();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReportDialog(
              response: 'Original assistant output',
              reporting: reporting,
            ),
          ),
        ),
      );
      expect(
        find.text('Send to https://reports.example.invalid'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Send report'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Reason'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Personal information').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Edited excerpt');
      expect(reporting.submissions, isEmpty);
      await tester.tap(find.text('Send report'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Delivery could not be confirmed'),
        findsOneWidget,
      );
      expect(find.text('Edited excerpt'), findsOneWidget);
      await tester.tap(find.text('Send report'));
      await tester.pumpAndSettle();
      expect(reporting.submissions, [
        (ReportReason.privacy, 'Edited excerpt'),
        (ReportReason.privacy, 'Edited excerpt'),
      ]);
      expect(find.text('Report sent'), findsOneWidget);
    },
  );
}
