import 'package:calservices_customer/features/tracking/domain/tracking_models.dart';
import 'package:flutter_test/flutter_test.dart';

TrackingUpdate _rest({String? otp, String? startOtp, String status = 'in_progress'}) => TrackingUpdate.fromJson({
      'status': status,
      'delivery_otp': otp,
      'start_otp': startOtp,
    }, isWs: false);

void main() {
  test('a code the server no longer sends (expired, tried too often) leaves the screen', () {
    final shown = _rest(otp: '482913');
    expect(shown.deliveryOtp, '482913');
    expect(shown.mergedWith(_rest(), partial: false).deliveryOtp, isNull);
  });

  test('a fresh code replaces the old one', () {
    expect(_rest(otp: '482913').mergedWith(_rest(otp: '771204'), partial: false).deliveryOtp, '771204');
  });

  test('live location frames carry no code and must not hide it', () {
    final frame = TrackingUpdate.fromJson({'status': 'in_progress'}, isWs: true);
    expect(_rest(otp: '482913').mergedWith(frame, partial: true).deliveryOtp, '482913');
  });

  test('the start code still stays between answers, as before', () {
    expect(_rest(startOtp: '112233', status: 'accepted').mergedWith(_rest(status: 'accepted'), partial: false).startOtp, '112233');
  });
}
