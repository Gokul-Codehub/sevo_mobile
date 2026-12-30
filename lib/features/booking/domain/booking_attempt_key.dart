import '../../../core/errors/api_error.dart';

/// Whether the next "Confirm Booking" must re-send the same Idempotency-Key after [error].
///
/// Keep it only while the first attempt may still have created a booking (lost answer, server trouble, still being
/// processed, or the server said so): re-sending the key then returns that booking instead of making a second one.
/// A clear refusal (area not covered, slot full, coupon expired...) means nothing was booked. The customer will change
/// something and try again, and that is a new booking which needs a new key - the server rejects a key that comes back
/// with different details.
bool keepBookingKeyAfter(Object? error) => switch (error) {
      ValidationError(:final code) => code == 'BOOKING_IN_PROGRESS' || code == 'IDEMPOTENCY_PAYLOAD_MISMATCH',
      UnauthorizedError() || ForbiddenError() || NotFoundError() => false,
      _ => true,
    };
