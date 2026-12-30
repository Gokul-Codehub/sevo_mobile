import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/api_error.dart';
import '../data/prebooking_models.dart';
import '../data/prebooking_repository.dart';

/// Which pre-order products answer the typed text, as the server sees it.
class PreBookSearchAnswer {
  const PreBookSearchAnswer({this.ids = const [], this.exact = true, this.didYouMean});

  /// Seller product ids, best first.
  final List<int> ids;

  /// False when nothing fits and [ids] are only the closest ones.
  final bool exact;

  /// The spelling the server understood ("tomatto" -> "tomato").
  final String? didYouMean;

  factory PreBookSearchAnswer.fromJson(dynamic data) {
    final m = data is Map ? data : const {};
    final dym = '${m['did_you_mean'] ?? ''}'.trim();
    return PreBookSearchAnswer(
      ids: [for (final i in (m['ids'] is List ? m['ids'] as List : const [])) if (int.tryParse('$i') != null) int.parse('$i')],
      exact: m['exact'] != false,
      didYouMean: dym.isEmpty ? null : dym,
    );
  }
}

final _notWord = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);
List<String> _words(String s) => s.toLowerCase().split(_notWord).where((w) => w.isNotEmpty).toList();

/// The phone's own match over the list it already has, so results appear while typing and also without a connection:
/// every typed word must start a word of the product's name, size or category.
List<PreBookProduct> matchPreBook(List<PreBookCategory> categories, String query) {
  final typed = _words(query);
  if (typed.isEmpty) return const [];
  final seen = <int>{};
  final byName = <PreBookProduct>[];
  final others = <PreBookProduct>[];
  for (final p in [for (final c in categories) ...c.products]) {
    final name = _words(p.title);
    final all = [...name, ..._words(p.sizeText), ..._words(p.categoryName)];
    if (!typed.every((t) => all.any((w) => w.startsWith(t))) || !seen.add(p.sellerProductId)) continue;
    (typed.every((t) => name.any((w) => w.startsWith(t))) ? byName : others).add(p);
  }
  return [...byName, ...others];
}

/// What to show: the server's order first (it knows spelling mistakes and local words), then whatever only the phone
/// matched. Ids that are not on the list (any more) are left out, so nothing but pre-order products can appear.
List<PreBookProduct> mergePreBookResults(List<PreBookCategory> categories, List<PreBookProduct> local, PreBookSearchAnswer? server) {
  if (server == null) return local;
  // "Closest" results only help when the phone found nothing itself.
  if (!server.exact && local.isNotEmpty) return local;
  final byId = {for (final c in categories) for (final p in c.products) p.sellerProductId: p};
  final ids = <int>{...server.ids.where(byId.containsKey), for (final p in local) p.sellerProductId};
  return [for (final id in ids) byId[id]!];
}

/// The server's answer for a text; null when it could not be reached (an older server has no such search).
final preBookSearchProvider = FutureProvider.autoDispose.family<PreBookSearchAnswer?, String>((ref, query) async {
  if (query.length < 2) return null;
  final link = ref.keepAlive();
  final result = await ref.watch(preBookingRepositoryProvider).search(query);
  switch (result) {
    case Success(:final data):
      Future<void>.delayed(const Duration(minutes: 1), link.close);
      return data;
    case Failure():
      link.close();
      return null;
  }
});
