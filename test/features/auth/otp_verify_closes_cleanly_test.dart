import 'package:calservices_customer/features/auth/domain/otp_autofill.dart';
import 'package:calservices_customer/features/auth/presentation/screens/otp_verify_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Closing the code page used `ref` after the page was gone ("Cannot use ref after the widget was disposed"), so the
/// SMS reader was never stopped.
class _Reader extends NoopOtpAutofill {
  _Reader();
  int stopped = 0;

  @override
  Future<void> stop() async => stopped++;
}

void main() {
  testWidgets('closing the code page stops the SMS reader and throws nothing', (tester) async {
    final reader = _Reader();
    Widget app(Widget home) => ProviderScope(
          overrides: [otpAutofillProvider.overrideWithValue(reader)],
          child: MaterialApp(home: home),
        );
    await tester.pumpWidget(app(const OtpVerifyScreen(identifier: '9000000000', channel: 'phone')));
    await tester.pump(const Duration(seconds: 1));

    await tester.pumpWidget(app(const SizedBox.shrink()));
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
    expect(reader.stopped, greaterThanOrEqualTo(1));
  });
}
