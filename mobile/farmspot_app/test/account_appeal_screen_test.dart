import 'package:farmspot_app/screens/account_appeal_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets(
    'shows the deadline and closes the form when the server expires it',
    (tester) async {
      tester.view.physicalSize = const Size(420, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final client = MockClient((request) async {
        expect(request.url.path, endsWith('/appeals/account'));
        expect(request.bodyFields, {
          'appeal_token': 'appeal-ticket',
          'reason': 'Please review this decision.',
        });
        return http.Response(
          '{"code":"ACCOUNT_APPEAL_EXPIRED","message":"The 72-hour appeal window has closed. This account is locked."}',
          403,
        );
      });
      addTearDown(client.close);

      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: AccountAppealScreen(
              email: 'buyer@example.test',
              appealToken: 'appeal-ticket',
              takedownReason: 'Listing policy',
              deadline: DateTime.utc(2026, 11, 29, 10),
            ),
          ),
        );
        expect(find.text('Submit by'), findsOneWidget);
        expect(find.textContaining('6:00 PM Philippine time'), findsOneWidget);
        expect(find.byIcon(Icons.shield_outlined), findsNothing);
        expect(find.text('Listing policy'), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);
        await tester.enterText(
          find.byType(TextField),
          'Please review this decision.',
        );
        await tester.tap(find.text('Submit appeal'));
        await tester.pumpAndSettle();

        expect(find.textContaining('This account is locked.'), findsOneWidget);
        expect(find.text('Submit appeal'), findsNothing);
      }, () => client);
    },
  );

  testWidgets('a pasted explanation is capped at 2,000 characters', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: AccountAppealScreen(
          email: 'buyer@example.test',
          appealToken: 'test-ticket',
        ),
      ),
    );

    final explanation = find.byType(TextField);
    await tester.ensureVisible(explanation);
    await tester.enterText(explanation, 'x' * 2100);
    await tester.pump();

    expect(tester.widget<TextField>(explanation).controller!.text.length, 2000);
    expect(tester.takeException(), isNull);
  });
}
