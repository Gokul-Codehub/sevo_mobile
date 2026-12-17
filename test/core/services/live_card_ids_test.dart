import 'package:calservices_customer/core/services/notification_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// The server (app_foundation/live_tracking.py) and the app must pick the SAME notification slot for a grocery order,
/// otherwise the server's updates and the app's own would show as two cards.
void main() {
  test('grocery order slot matches the server: 100000000 + the order digits', () {
    expect(NotificationService.liveIdForOrderNumber('ORD00123'), 100000123);
    expect(NotificationService.liveIdForOrderNumber('MKT-00045'), 100000045);
    expect(NotificationService.liveIdForOrderNumber('ORD00124'), isNot(NotificationService.liveIdForOrderNumber('ORD00123')));
  });

  test('a booking id and an order never share a slot', () {
    final booking = NotificationService.liveIdFor(123);
    final order = NotificationService.liveIdFor(NotificationService.liveIdForOrderNumber('ORD00123'));
    expect(booking, isNot(order));
    expect(booking, 900123);
    expect(order, 100000123); // order ids pass through unchanged
  });
}
