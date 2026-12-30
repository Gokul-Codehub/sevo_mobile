import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// Runs around every test file. The app's fonts are bundled, so the first screen of a file used to start loading them
/// in the middle of a test ("An animation is still running even after the widget tree was disposed"). They are loaded
/// here first instead. Files with plain tests only (no widgets) are left alone.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  setUpAll(() async {
    if (BindingBase.debugBindingType() == null) return;
    for (final weight in [FontWeight.w400, FontWeight.w500, FontWeight.w600, FontWeight.w700, FontWeight.w800]) {
      GoogleFonts.inter(fontWeight: weight);
    }
    for (final weight in [FontWeight.w700, FontWeight.w800, FontWeight.w900]) {
      GoogleFonts.poppins(fontWeight: weight);
    }
    GoogleFonts.baloo2(fontWeight: FontWeight.w800);
    try {
      await GoogleFonts.pendingFonts();
    } catch (e) {
      debugPrint('fonts not ready for the tests: $e');
    }
    await Future<void>.delayed(Duration.zero); // the "fonts changed" message goes out now, not inside a test
  });
  await testMain();
}
