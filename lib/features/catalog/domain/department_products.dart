import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/api_error.dart';
import '../../../core/loading/load_queue.dart';
import '../data/marketplace_catalog_repository.dart';

/// What a category page shows right now.
class DepartmentProducts {
  const DepartmentProducts({
    this.products = const [],
    this.loading = true,
    this.loadingMore = false,
    this.hasMore = false,
    this.error,
    this.moreFailed = false,
  });

  /// One card per product, ready to draw. Sold-out products are added at the very end, once everything has arrived.
  final List<MarketplaceProduct> products;

  /// Nothing to show yet: the page draws its skeleton.
  final bool loading;
  final bool loadingMore;
  final bool hasMore;

  /// The first page could not be loaded.
  final ApiError? error;

  /// A later page could not be loaded: what is already there stays, with a "Try again" under it.
  final bool moreFailed;
}

/// A category's products, page by page: the first ones are on screen after ONE small request and the rest is loaded as
/// the customer scrolls towards it. (It used to download the whole category, up to 1,000 products, before showing one.)
class DepartmentProductsNotifier extends StateNotifier<DepartmentProducts> {
  DepartmentProductsNotifier(this._repo, this.categoryId, {this.onLoaded}) : super(const DepartmentProducts()) {
    unawaited(_loadUntilUseful());
  }

  final MarketplaceCatalogRepository _repo;
  final int categoryId;
  final void Function()? onLoaded;

  /// A page of only sold-out products or other sizes adds no card: keep going until this many new cards are there.
  static const _usefulCards = 8;
  static const _maxPagesInOneGo = 4;

  List<MarketplaceProduct> _rows = [];
  Set<int> _ids = {};
  int _page = 0;
  int _totalPages = 1;
  bool _busy = false;
  int _run = 0;

  static Future<Result<MarketplaceProductPage>> _fetch(MarketplaceCatalogRepository repo, int categoryId, int page) =>
      repo.getProducts(categoryId: categoryId, page: page, pageSize: LoadingRules.productsPerPage, raw: true);

  /// Gets the first page of the category the customer will probably open next onto the phone.
  static void loadAhead(MarketplaceCatalogRepository repo, int categoryId) =>
      LoadAhead.run('department-$categoryId', () => _fetch(repo, categoryId, 1));

  bool get _hasMore => _page < _totalPages;

  void loadMore() {
    if (_busy || !_hasMore || state.loading || state.moreFailed) return;
    unawaited(_loadUntilUseful());
  }

  /// "Try again" under a list whose next page failed.
  void retryMore() {
    if (_busy) return;
    unawaited(_loadUntilUseful());
  }

  /// Pull to refresh: the old list stays until the new first page is here.
  Future<void> refresh() async {
    _run++;
    _busy = false;
    final result = await _fetch(_repo, categoryId, 1);
    if (!mounted) return;
    if (result is Success<MarketplaceProductPage>) {
      _run++;
      _rows = [];
      _ids = {};
      _page = 0;
      _busy = false;
      _take(result.data);
      await _loadUntilUseful();
    } else if (result is Failure<MarketplaceProductPage>) {
      if (_page == 0) {
        state = DepartmentProducts(loading: false, error: result.error);
      } else {
        _show(loadingMore: false); // keep what is there
      }
    }
  }

  void _take(MarketplaceProductPage page) {
    _page++;
    _totalPages = page.totalPages;
    for (final p in page.products) {
      if (_ids.add(p.id)) _rows.add(p); // the same product can come twice when the shop changes between two pages
    }
    _show(loadingMore: false);
  }

  void _show({required bool loadingMore, bool moreFailed = false}) {
    final cards = arrangeProducts(_rows);
    state = DepartmentProducts(
      products: _hasMore ? cards.inStock : [...cards.inStock, ...cards.soldOut],
      loading: cards.inStock.isEmpty && _hasMore, // only sold-out ones so far: still looking for the first card
      loadingMore: loadingMore,
      hasMore: _hasMore,
      moreFailed: moreFailed,
    );
  }

  Future<void> _loadUntilUseful() async {
    if (_busy) return;
    _busy = true;
    final run = _run;
    final before = state.products.length;
    try {
      for (var i = 0; i < _maxPagesInOneGo || state.products.isEmpty; i++) {
        if (_page > 0 && (!_hasMore || state.products.length - before >= _usefulCards)) break;
        if (_page > 0) {
          _show(loadingMore: true);
        } else {
          state = const DepartmentProducts();
        }
        final result = await _fetch(_repo, categoryId, _page + 1);
        if (!mounted || run != _run) return;
        if (result is Success<MarketplaceProductPage>) {
          _take(result.data);
        } else if (result is Failure<MarketplaceProductPage>) {
          if (_page == 0 || state.products.isEmpty) {
            state = DepartmentProducts(loading: false, error: result.error);
          } else {
            _show(loadingMore: false, moreFailed: true);
          }
          return;
        }
      }
      if (_rows.isNotEmpty) onLoaded?.call();
    } finally {
      if (run == _run) _busy = false;
    }
  }
}

final departmentProductsProvider =
    StateNotifierProvider.autoDispose.family<DepartmentProductsNotifier, DepartmentProducts, int>((ref, categoryId) {
  Timer? timer;
  ref.onDispose(() => timer?.cancel());
  return DepartmentProductsNotifier(
    ref.watch(marketplaceCatalogRepositoryProvider),
    categoryId,
    // Coming back within a few minutes shows the list again at once, as long as it was.
    onLoaded: () {
      if (timer != null) return;
      final link = ref.keepAlive();
      timer = Timer(const Duration(minutes: 3), link.close);
    },
  );
});
