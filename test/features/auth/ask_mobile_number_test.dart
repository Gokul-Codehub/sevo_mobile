import 'package:calservices_customer/features/auth/domain/auth_models.dart';
import 'package:calservices_customer/features/auth/domain/auth_notifier.dart';
import 'package:calservices_customer/features/auth/presentation/widgets/ask_mobile_number.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// A signed-in customer whose number can be saved without a server. [refuse] = the server's message, if it says no.
class _FakeAuth extends AuthNotifier {
  _FakeAuth(this.user, {this.refuse});

  final UserProfile user;
  final String? refuse;
  final saved = <String>[];

  @override
  AuthState build() => AuthAuthenticated(user: user);

  @override
  Future<String?> saveMobileNumber(String phone) async {
    saved.add(phone);
    if (refuse != null) return refuse;
    state = AuthAuthenticated(user: UserProfile(id: user.id, phone: phone, email: user.email));
    return null;
  }
}

const _emailOnly = UserProfile(id: 7, phone: 'meena@example.com', email: 'meena@example.com');

Future<List<String?>> _open(WidgetTester tester, _FakeAuth auth) async {
  final answers = <String?>[];
  await tester.pumpWidget(ProviderScope(
    overrides: [authProvider.overrideWith(() => auth)],
    child: MaterialApp(
      home: Scaffold(
        body: Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () async => answers.add(await ensureMobileNumber(context, ref)),
            child: const Text('Book'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('Book'));
  await tester.pumpAndSettle();
  return answers;
}

void main() {
  testWidgets('a customer with a number is not asked again', (tester) async {
    final answers = await _open(tester, _FakeAuth(const UserProfile(id: 7, phone: '9876501234')));
    expect(find.byType(MobileNumberSheet), findsNothing);
    expect(answers, ['9876501234']);
  });

  testWidgets('an email customer is asked, and the number is saved and used', (tester) async {
    final auth = _FakeAuth(_emailOnly);
    final answers = await _open(tester, auth);
    expect(find.byType(MobileNumberSheet), findsOneWidget);

    await tester.enterText(find.byType(TextField), '9876501234');
    await tester.tap(find.text('Save and continue'));
    await tester.pumpAndSettle();

    expect(auth.saved, ['9876501234']);
    expect(answers, ['9876501234']);
    expect(find.byType(MobileNumberSheet), findsNothing);
  });

  testWidgets('a wrong number is not saved', (tester) async {
    final auth = _FakeAuth(_emailOnly);
    final answers = await _open(tester, auth);
    await tester.enterText(find.byType(TextField), '98765');
    await tester.tap(find.text('Save and continue'));
    await tester.pumpAndSettle();
    expect(auth.saved, isEmpty);
    expect(answers, isEmpty);
    expect(find.text('Mobile number must be exactly 10 digits'), findsOneWidget);
  });

  testWidgets('a number of another account: the server message is shown and nothing is booked', (tester) async {
    final answers = await _open(tester, _FakeAuth(_emailOnly, refuse: 'This number is already in use.'));
    await tester.enterText(find.byType(TextField), '9876501234');
    await tester.tap(find.text('Save and continue'));
    await tester.pumpAndSettle();
    expect(find.text('This number is already in use.'), findsOneWidget);
    expect(answers, isEmpty);
  });

  testWidgets('closing the sheet gives no number, so no booking', (tester) async {
    final answers = await _open(tester, _FakeAuth(_emailOnly));
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(answers, [null]);
  });
}
