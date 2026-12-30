import 'package:calservices_customer/core/errors/api_error.dart';
import 'package:calservices_customer/features/booking/domain/booking_attempt_key.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a clear refusal needs a new key for the corrected booking', () {
    for (final e in const <ApiError>[
      ValidationError('Not available at your location.'),
      ValidationError('Slot is full.', code: 'SLOT_FULL'),
      UnauthorizedError(),
      ForbiddenError(),
      NotFoundError(),
    ]) {
      expect(keepBookingKeyAfter(e), isFalse, reason: '$e');
    }
  });

  test('the same key is re-sent while the first attempt may have booked', () {
    for (final e in const <ApiError>[
      NetworkError(),
      ServerError(),
      ParseError(),
      UnknownError(),
      ValidationError('Please wait.', code: 'BOOKING_IN_PROGRESS'),
      ValidationError('Already placed.', code: 'IDEMPOTENCY_PAYLOAD_MISMATCH'),
    ]) {
      expect(keepBookingKeyAfter(e), isTrue, reason: '$e');
    }
  });
}
