import 'package:calservices_customer/features/ai_assistant/presentation/widgets/ai_invoice_opener.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('invoice links from the chatbot are recognised, ordinary links are not', () {
    expect(isAiInvoiceLink('/api/booking/123/invoice/'), isTrue);
    expect(isAiInvoiceLink('https://sevo.co.in/api/booking/SR-1001/invoice/'), isTrue);
    expect(isAiInvoiceLink('/api/orders/marketplace/SV1001/invoice/'), isTrue);
    expect(isAiInvoiceLink('/api/orders/marketplace/SV1001/invoice/7/'), isTrue);
    expect(isAiInvoiceLink('https://example.com/api/booking/1/invoice/'), isFalse);
    expect(isAiInvoiceLink('/account/bookings'), isFalse);
    expect(isAiInvoiceLink('/marketplace/products/42'), isFalse);
  });
}
