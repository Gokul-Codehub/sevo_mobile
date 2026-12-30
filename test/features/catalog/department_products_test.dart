import 'package:calservices_customer/core/errors/api_error.dart';
import 'package:calservices_customer/core/network/api_client.dart';
import 'package:calservices_customer/features/catalog/data/marketplace_catalog_repository.dart';
import 'package:calservices_customer/features/catalog/domain/department_products.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

MarketplaceProduct _p(int id, {bool inStock = true, int? group, int price = 10}) => MarketplaceProduct.fromJson({
      'id': id,
      'title': 'Product $id',
      'selling_price': '$price',
      'in_stock': inStock,
      if (group != null) 'variant_group_id': group,
    });

/// A category with fixed pages; [broken] pages fail.
class _Repo extends MarketplaceCatalogRepository {
  _Repo(this.pages) : super(api: ApiClient.withDio(Dio()));
  List<List<MarketplaceProduct>> pages;
  final broken = <int>{};
  final asked = <int>[];

  @override
  Future<Result<MarketplaceProductPage>> getProducts({
    int? categoryId,
    String? categorySlug,
    String? search,
    String? brand,
    int page = 1,
    int pageSize = 60,
    bool raw = false,
    bool allPages = false,
  }) async {
    asked.add(page);
    if (broken.contains(page)) return const Failure(NetworkError());
    return Success(MarketplaceProductPage(products: pages[page - 1], count: 0, page: page, totalPages: pages.length));
  }
}

List<MarketplaceProduct> _range(int from, int count) => [for (var i = from; i < from + count; i++) _p(i)];

Future<void> _wait() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  test('the first page shows after one request; the rest comes only when asked for', () async {
    final repo = _Repo([_range(1, 10), _range(11, 10), _range(21, 10)]);
    final n = DepartmentProductsNotifier(repo, 5);
    addTearDown(n.dispose);
    expect(n.state.loading, isTrue);
    await _wait();
    expect(repo.asked, [1]);
    expect((n.state.products.length, n.state.hasMore), (10, true));

    n.loadMore();
    n.loadMore(); // a second nudge while it is on its way does nothing
    await _wait();
    expect(repo.asked, [1, 2]);
    expect(n.state.products, hasLength(20));
    n.loadMore();
    await _wait();
    n.loadMore();
    await _wait();
    expect(repo.asked, [1, 2, 3]);
    expect((n.state.products.length, n.state.hasMore), (30, false));
  });

  test('sold-out products wait for the end of the list, and none is lost', () async {
    final repo = _Repo([
      [_p(1, inStock: false), ..._range(2, 9)],
      [..._range(11, 9), _p(10)],
    ]);
    final n = DepartmentProductsNotifier(repo, 5);
    addTearDown(n.dispose);
    await _wait();
    expect(n.state.products.map((p) => p.id), isNot(contains(1)));
    n.loadMore();
    await _wait();
    expect(n.state.products.last.id, 1);
    expect(n.state.products.map((p) => p.id).toSet(), {for (var i = 1; i < 20; i++) i});
    expect(n.state.products, hasLength(19)); // product 10 came on both pages
  });

  test('a first page with nothing to buy goes on by itself instead of showing an empty category', () async {
    final repo = _Repo([
      for (var page = 0; page < 6; page++) [_p(page + 1, inStock: false)],
      _range(100, 9),
    ]);
    final n = DepartmentProductsNotifier(repo, 5);
    addTearDown(n.dispose);
    await _wait();
    expect(n.state.products.first.id, 100);
    expect(n.state.products, hasLength(15));
  });

  test('sizes of one product on two pages stay one card', () async {
    final repo = _Repo([
      [_p(1, group: 7, price: 50), ..._range(2, 9)],
      [_p(20, group: 7, price: 20), ..._range(21, 9)],
    ]);
    final n = DepartmentProductsNotifier(repo, 5);
    addTearDown(n.dispose);
    await _wait();
    n.loadMore();
    await _wait();
    final cards = n.state.products.where((p) => p.variantGroupId == 7);
    expect(cards.single.id, 20);
    expect(cards.single.variants, hasLength(2));
  });

  test('a failed first page is an error, not an empty category', () async {
    final repo = _Repo([_range(1, 3)])..broken.add(1);
    final n = DepartmentProductsNotifier(repo, 5);
    addTearDown(n.dispose);
    await _wait();
    expect(n.state.error, isA<NetworkError>());
    expect(n.state.loading, isFalse);
  });

  test('a failed later page keeps the list and can be tried again', () async {
    final repo = _Repo([_range(1, 10), _range(11, 10)])..broken.add(2);
    final n = DepartmentProductsNotifier(repo, 5);
    addTearDown(n.dispose);
    await _wait();
    n.loadMore();
    await _wait();
    expect((n.state.moreFailed, n.state.products.length), (true, 10));
    n.loadMore(); // scrolling does not hammer a failing server
    await _wait();
    expect(repo.asked, [1, 2]);
    repo.broken.clear();
    n.retryMore();
    await _wait();
    expect((n.state.moreFailed, n.state.products.length), (false, 20));
  });

  test('pull to refresh keeps the old list until the new one is here, also when it fails', () async {
    final repo = _Repo([_range(1, 10)]);
    final n = DepartmentProductsNotifier(repo, 5);
    addTearDown(n.dispose);
    await _wait();
    repo.pages = [_range(50, 10)];
    final done = n.refresh();
    expect(n.state.products.first.id, 1);
    await done;
    expect(n.state.products.first.id, 50);
    repo.broken.add(1);
    await n.refresh();
    expect(n.state.products.first.id, 50);
    expect(n.state.error, isNull);
  });
}
