import 'package:calservices_customer/core/foundation/foundation_controller.dart';
import 'package:calservices_customer/core/foundation/foundation_models.dart';
import 'package:calservices_customer/features/prebooking/presentation/prebook_page_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(FoundationConfig config) => ProviderScope(
      overrides: [remoteConfigProvider.overrideWithValue(config)],
      child: const MaterialApp(
        home: Scaffold(body: Align(alignment: Alignment.topCenter, child: SizedBox(width: 304, child: PreBookPageBanner()))),
      ),
    );

void main() {
  testWidgets('shows the built-in picture at 14:5 until the admin sets one', (tester) async {
    await tester.pumpWidget(_host(FoundationConfig.defaults));
    final image = tester.widget<Image>(find.byType(Image)).image as AssetImage;
    expect(image.assetName, PreBookPageBanner.builtIn);
    expect(tester.getSize(find.byType(ClipRRect)), const Size(280, 100));
  });

  testWidgets('the admin can switch it off', (tester) async {
    await tester.pumpWidget(_host(const FoundationConfig(settings: {'preorder_banner_enabled': false})));
    expect(find.byType(Image), findsNothing);
    expect(tester.getSize(find.byType(PreBookPageBanner)).height, 0);
  });
}
