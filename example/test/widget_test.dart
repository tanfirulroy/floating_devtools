import 'package:example/main.dart';
import 'package:floating_devtools/floating_devtools.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Example app simulates logs and switches environment', (
    WidgetTester tester,
  ) async {
    final controller = FloatingDevToolsController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(FloatingDevToolsExampleApp(controller: controller));

    expect(find.text('https://dev.api.id'), findsOneWidget);
    expect(find.text('Onboarding status: Completed'), findsOneWidget);

    await tester.tap(find.text('Simulate POST 401 (Bearer Token Redaction)'));
    await tester.pump();

    expect(controller.networkLogs.length, 1);
    expect(
      controller.networkLogs.single.requestHeaders!['Authorization'],
      '***',
    );
    expect(controller.hasUnreadErrors, isTrue);

    await tester.tap(find.byIcon(Icons.bug_report_rounded));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tools'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Switch API Environment'));
    await tester.pump();

    await tester.tap(find.text('Storage'));
    await tester.pumpAndSettle();
    expect(find.text('has_seen_onboarding'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();

    expect(find.text('https://staging.api.id'), findsOneWidget);
    expect(
      find.text('Onboarding status: Pending (will show on next launch)'),
      findsOneWidget,
    );
  });
}
