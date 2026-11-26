import 'package:calservices_customer/features/addresses/domain/address_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Address.formattedAddress', () {
    test('runs from the plot number to the pincode', () {
      const a = Address(
        id: 1,
        addressLine1: '6/173-7',
        addressLine2: 'Some Street',
        landmark: 'Bus stand',
        city: 'Hosur',
        state: 'Tamil Nadu',
        postalCode: '635103',
      );
      expect(a.formattedAddress, '6/173-7, Some Street, Near Bus stand, Hosur, Tamil Nadu - 635103');
    });

    test('does not double the "Near" prefix', () {
      const a = Address(id: 1, addressLine1: '1', landmark: 'Near temple', city: 'Hosur', postalCode: '635109');
      expect(a.formattedAddress, '1, Near temple, Hosur, 635109');
    });

    test('leaves out the parts that are missing', () {
      const a = Address(id: 1, addressLine1: 'Plot 9', city: '', postalCode: '');
      expect(a.formattedAddress, 'Plot 9');
    });
  });
}
