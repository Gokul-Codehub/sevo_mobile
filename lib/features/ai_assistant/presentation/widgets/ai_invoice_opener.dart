import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../core/errors/api_error.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../shared/utils/app_toast.dart';
import '../../../booking/data/booking_repository.dart';
import '../../../booking/presentation/screens/pdf_viewer_screen.dart';
import '../../../orders/data/grocery_orders_repository.dart';

/// Invoice links the chatbot writes (`/api/booking/<id>/invoice/`, `/api/orders/marketplace/<n>/invoice/`) are API
/// downloads that need the customer's sign-in. In a browser they would fail, so the app fetches the PDF itself and
/// shows it in its own viewer (with Save and Share), the same as the Invoice button on a booking.
final _bookingInvoice = RegExp(r'^/(?:api/)?booking/([A-Za-z0-9_-]+)/invoice/?$');
final _orderInvoice = RegExp(r'^/(?:api/)?orders/marketplace/([A-Za-z0-9_-]+)/invoice(?:/(\d+))?/?$');

String? _pathOf(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null) return null;
  if (uri.hasScheme && !(uri.host == 'sevo.co.in' || uri.host.endsWith('.sevo.co.in'))) return null;
  return uri.path;
}

bool isAiInvoiceLink(String raw) {
  final path = _pathOf(raw);
  return path != null && (_bookingInvoice.hasMatch(path) || _orderInvoice.hasMatch(path));
}

Future<void> openAiInvoice(BuildContext context, WidgetRef ref, String raw) async {
  final path = _pathOf(raw) ?? '';
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final router = GoRouter.of(context);
  void toast(String m, [AppToastType t = AppToastType.error]) {
    if (messenger.mounted) AppToast.show(messenger.context, m, type: t);
  }

  try {
    String? title;
    Result<Uint8List>? pdf;
    final booking = _bookingInvoice.firstMatch(path);
    final order = _orderInvoice.firstMatch(path);
    toast('Preparing invoice…', AppToastType.info);
    if (booking != null) {
      final code = booking.group(1)!;
      title = 'Invoice $code';
      pdf = await ref.read(bookingRepositoryProvider).downloadInvoice(int.tryParse(code) ?? code);
    } else if (order != null) {
      final number = order.group(1)!;
      final repo = ref.read(groceryOrdersRepositoryProvider);
      var seller = int.tryParse(order.group(2) ?? '');
      if (seller == null) {
        final list = await repo.invoices(number);
        final invoices = list is Success<List<OrderInvoice>> ? list.data : const <OrderInvoice>[];
        if (invoices.isEmpty) {
          toast('The invoice is not available yet. It is issued once the order is delivered.', AppToastType.info);
          return;
        }
        if (invoices.length > 1) {
          // One invoice per seller: the order page lists them all.
          if (navigator.canPop()) navigator.pop();
          router.push('/grocery-orders/$number');
          return;
        }
        seller = invoices.first.sellerId;
      }
      title = 'Invoice $number';
      pdf = await repo.invoicePdf(number, seller);
    }
    if (pdf == null) return;
    switch (pdf) {
      case Success<Uint8List>(:final data):
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/${title!.replaceAll(RegExp(r'[^A-Za-z0-9\-_]+'), '_')}.pdf');
        await file.writeAsBytes(data, flush: true);
        messenger.hideCurrentSnackBar();
        await navigator.push(MaterialPageRoute<void>(
          builder: (_) => PdfViewerScreen(filePath: file.path, title: title!, shareSubject: title),
        ));
      case Failure<Uint8List>(:final error):
        toast(error.message);
    }
  } catch (e) {
    AppLogger.d('ai_invoice', 'open failed: $e');
    toast('Could not open the invoice. Please try again.');
  }
}
