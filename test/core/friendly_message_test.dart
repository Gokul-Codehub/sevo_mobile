import 'package:calservices_customer/core/errors/friendly_message.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FriendlyMessage.polish', () {
    test('keeps sentences the server wrote for people', () {
      expect(FriendlyMessage.polish('Maximum of 10 saved addresses allowed.'), 'Maximum of 10 saved addresses allowed.');
    });

    test('strips the exception class prefix', () {
      expect(FriendlyMessage.polish('ValidationError: Enter a valid pincode.'), 'Enter a valid pincode.');
    });

    test('network failures become the offline message', () {
      expect(FriendlyMessage.polish('SocketException: Failed host lookup: api.example.com'), FriendlyMessage.offline);
    });

    test('timeouts get a plain explanation', () {
      expect(FriendlyMessage.polish('Connection timed out'), contains('longer than usual'));
    });

    test('developer text is replaced', () {
      expect(FriendlyMessage.polish("type 'Null' is not a subtype of type 'String'"), FriendlyMessage.generic);
      expect(FriendlyMessage.polish('DioException [bad response]: status code of 404'), FriendlyMessage.generic);
    });

    test('empty input falls back to the generic message', () {
      expect(FriendlyMessage.polish('   '), FriendlyMessage.generic);
    });
  });
}
