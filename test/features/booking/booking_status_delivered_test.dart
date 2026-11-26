import 'package:calservices_customer/features/booking/domain/booking_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('delivery statuses', () {
    test('"delivered" counts as completed in either letter case', () {
      expect(bookingStageOf('delivered'), BookingStage.completed);
      expect(bookingStageOf('DELIVERED'), BookingStage.completed);
    });

    test('a delivered order is finished, an on-the-way one is not', () {
      expect(isBookingFinished('delivered'), isTrue);
      expect(isBookingFinished('on_the_way'), isFalse);
    });
  });
}
