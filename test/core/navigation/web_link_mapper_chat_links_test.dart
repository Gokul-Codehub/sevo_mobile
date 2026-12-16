import 'package:flutter_test/flutter_test.dart';
import 'package:calservices_customer/core/navigation/web_link_mapper.dart';

/// The chatbot writes website paths. In the app each of them must open an app screen, not the browser.
void main() {
  String? route(String url) => resolveWebLink(url).route;

  test('chatbot product, order, help and contact links stay inside the app', () {
    expect(route('/marketplace/products/42'), '/products/42');
    expect(route('https://sevo.co.in/marketplace/products/42'), '/products/42');
    expect(route('/marketplace/orders'), '/grocery-orders');
    expect(route('/marketplace/orders/SV1001'), '/grocery-orders/SV1001');
    expect(route('/help'), '/support');
    expect(route('/contact'), '/support/new');
    expect(route('/account/bookings'), '/bookings');
    expect(route('/booking/services?category=cleaning'), '/categories/cleaning');
    expect(resolveWebLink('/vegetables').groceriesHome, isTrue);
    expect(resolveWebLink('/trucks/hosur').route, '/goods-transport/booking?category=truck');
  });

  test('only pages the app has no screen for, and other websites, open the browser', () {
    expect(resolveWebLink('https://example.com/offer').external, isNotNull);
    expect(resolveWebLink('/some/unknown/page').external, isNotNull);
  });
}
