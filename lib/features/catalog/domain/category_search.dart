import '../../../core/navigation/storefront_routes.dart';
import '../data/marketplace_catalog_repository.dart';
import 'catalog_models.dart';
import 'search_keywords.dart';

// Category names in the search: which categories (of any level) go with what is typed, and in which levels the results
// stand. Everything comes from the category tree the app already holds, so it is instant and follows the seller hub.

/// A category offered in the search, with the levels above it: "Shampoo", in "Beauty & Personal Care › Hair".
class CategoryMatch {
  const CategoryMatch({
    required this.id,
    required this.name,
    required this.route,
    this.parents = const [],
    this.imageUrl,
    this.below = const [],
  });

  final int id;
  final String name;
  final String route;

  /// Names of the levels above it, the top level first.
  final List<String> parents;
  final String? imageUrl;

  /// The levels right below it that have something to buy.
  final List<CategoryMatch> below;

  String get trail => parents.join(kLevelSeparator);
}

const kLevelSeparator = ' › ';

/// Categories that are only offered to somebody who asks for them by this word (the server's search does the same).
const _discreet = {'sexual'};

const _littleWords = {'and', 'the', 'for', 'of', 'in'};
final _notWord = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);

List<String> _words(String s) =>
    s.toLowerCase().split(_notWord).where((w) => w.isNotEmpty && !_littleWords.contains(w)).toList();

String _single(String w) => w.length > 3 && w.endsWith('s') ? w.substring(0, w.length - 1) : w;

/// How well a category name goes with the typed words; 0 when it does not. Every typed word must start one of its words.
int _score(List<String> typed, String name, {required bool hasLevels}) {
  final words = _words(name);
  if (typed.isEmpty || words.isEmpty) return 0;
  if (!typed.every((t) => words.any((w) => w.startsWith(t) || _single(w) == _single(t)))) return 0;
  final whole = typed.length == words.length && typed.every((t) => words.any((w) => _single(w) == _single(t)));
  if (whole) return 100;
  final first = words.first.startsWith(typed.first) || _single(words.first) == _single(typed.first);
  // "snacks": the department "Snacks and Drinks" before a category further down.
  return first ? (hasLevels ? 70 : 50) : 20;
}

/// Every category of the tree with its path, the top level first and the category itself last.
Map<int, List<MarketplaceCategory>> categoryPaths(List<MarketplaceCategory> tree) {
  final out = <int, List<MarketplaceCategory>>{};
  void walk(List<MarketplaceCategory> nodes, List<MarketplaceCategory> above) {
    for (final n in nodes) {
      if (out.containsKey(n.id)) continue;
      final path = [...above, n];
      out[n.id] = path;
      walk(n.children, path);
    }
  }

  walk(tree, const []);
  return out;
}

CategoryMatch _groceryMatch(List<MarketplaceCategory> path, {bool withLevels = true}) {
  final c = path.last;
  return CategoryMatch(
    id: c.id,
    name: c.name.trim(),
    route: StorefrontRoutes.groceryCategory(c.slug),
    parents: [for (final p in path.take(path.length - 1)) p.name.trim()],
    imageUrl: c.image,
    below: !withLevels
        ? const []
        : [
            for (final k in c.children)
              if (k.hasAnyProducts && k.slug.isNotEmpty && !_isDiscreet([k])) _groceryMatch([...path, k], withLevels: false),
          ],
  );
}

bool _isDiscreet(List<MarketplaceCategory> path) => path.any((c) => _words(c.name).any(_discreet.contains));

/// The category that really holds the products: "Fresh Fruits" with nothing but "Fruits" in it is the same as "Fruits".
int _contentOf(MarketplaceCategory c) {
  var node = c;
  while (true) {
    final kids = node.children.where((k) => k.hasAnyProducts).toList();
    if (kids.length != 1 || kids.first.totalProductCount != node.totalProductCount) return node.id;
    node = kids.first;
  }
}

/// Grocery categories of any level whose name goes with [query], best first. Only ones with products.
List<CategoryMatch> matchGroceryCategories(List<MarketplaceCategory> tree, String query, {int limit = 3}) {
  if (query.trim().length < 2) return const [];
  final paths = categoryPaths(tree).values.where((p) => p.last.hasAnyProducts && p.last.slug.isNotEmpty).toList();

  List<({List<MarketplaceCategory> path, int score})> find(List<String> typed) {
    final hits = <({List<MarketplaceCategory> path, int score})>[];
    for (final path in paths) {
      final s = _score(typed, path.last.name, hasLevels: path.last.children.isNotEmpty);
      if (s == 0 || (s < 100 && _isDiscreet(path) && !typed.any(_discreet.contains))) continue;
      hits.add((path: path, score: s));
    }
    return hits;
  }

  var hits = find(_words(query));
  final q = query.trim().toLowerCase();
  if (hits.isEmpty && q.length >= 6) {
    // A spelling mistake: "shampo", "choclates". Strict, as most words are products and not categories: "pepper" is not
    // "Pampers", "wheat" is not "Heat & Eat".
    final known = {
      for (final p in paths)
        if (!_isDiscreet(p)) ..._words(p.last.name).where((w) => w[0] == q[0]),
    };
    final near = fuzzyMatches(q, known, limit: limit, maxDistance: q.length < 7 ? 1 : 2).toSet();
    hits = [for (final p in paths) if (_words(p.last.name).any(near.contains)) (path: p, score: 10)];
  }
  hits.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    return byScore != 0 ? byScore : b.path.last.totalProductCount.compareTo(a.path.last.totalProductCount);
  });
  final seen = <int>{};
  return [
    for (final h in hits)
      if (seen.add(_contentOf(h.path.last))) _groceryMatch(h.path),
  ].take(limit).toList();
}

/// The same for Services: categories and the services inside them.
List<CategoryMatch> matchServiceCategories(List<Category> categories, String query, {int limit = 3}) {
  final typed = _words(query);
  if (query.trim().length < 2) return const [];
  final hits = <({CategoryMatch match, int score})>[];
  for (final c in categories) {
    if (!c.isActive || c.slug.isEmpty || c.flowType == CatalogFlowType.grocery) continue;
    final route = StorefrontRoutes.serviceCategory(c.slug);
    final below = [
      for (final s in c.subcategories)
        if (s.slug.isNotEmpty && s.name.trim().isNotEmpty)
          CategoryMatch(
            id: s.id,
            name: s.name.trim(),
            route: '$route?sub=${Uri.encodeQueryComponent(s.slug)}',
            parents: [c.name.trim()],
            imageUrl: s.image,
          ),
    ];
    final own = _score(typed, c.name, hasLevels: below.isNotEmpty);
    if (own > 0) {
      hits.add((
        match: CategoryMatch(id: c.id, name: c.name.trim(), route: route, imageUrl: c.image, below: below),
        score: own,
      ));
    }
    for (final s in below) {
      final score = _score(typed, s.name, hasLevels: false);
      if (score > 0) hits.add((match: s, score: score));
    }
  }
  final order = {for (var i = 0; i < hits.length; i++) hits[i]: i};
  hits.sort((a, b) => b.score != a.score ? b.score.compareTo(a.score) : order[a]!.compareTo(order[b]!));
  return [for (final h in hits) h.match].take(limit).toList();
}

/// The categories the matching products stand in ("dove" -> Shampoo, Bathing Soaps), without those already [shown].
List<CategoryMatch> categoriesOfProducts(
  List<MarketplaceCategory> tree,
  List<SearchDepartment> departments, {
  Iterable<int> shown = const [],
  int limit = 3,
}) {
  final paths = categoryPaths(tree);
  final skip = {for (final id in shown) if (paths[id] != null) _contentOf(paths[id]!.last)};
  return [
    for (final d in departments)
      if (paths[d.id] != null && paths[d.id]!.last.slug.isNotEmpty && skip.add(_contentOf(paths[d.id]!.last)))
        _groceryMatch(paths[d.id]!, withLevels: false),
  ].take(limit).toList();
}

// ── The levels of a results page ─────────────────────────────────────────────

/// A category the results stand in, with the levels below it that also have results.
class LevelNode {
  LevelNode(this.id, this.name);

  final int id;
  final String name;
  final List<LevelNode> children = [];

  /// Results stand directly in it, not only in the levels below.
  bool own = false;
}

/// The server names the categories of the results; this puts them under their levels. A level that holds nothing but one
/// other is left out ("Fresh vegetables" > "Vegetables" is one step, not two).
List<LevelNode> resultLevels(List<MarketplaceCategory> tree, List<SearchDepartment> departments) {
  final paths = categoryPaths(tree);
  final roots = <LevelNode>[];
  for (final d in departments) {
    var level = roots;
    final steps = [
      for (final c in paths[d.id] ?? const <MarketplaceCategory>[]) (id: c.id, name: c.name.trim()),
    ];
    if (steps.isEmpty) steps.add((id: d.id, name: d.name)); // not in the tree (yet): on its own
    for (final step in steps) {
      var node = level.where((n) => n.id == step.id).firstOrNull;
      if (node == null) {
        node = LevelNode(step.id, step.name);
        level.add(node);
      }
      if (step == steps.last) node.own = true;
      level = node.children;
    }
  }

  LevelNode short(LevelNode n) {
    var node = n;
    while (!node.own && node.children.length == 1) {
      node = node.children.first;
    }
    final kids = [for (final k in node.children) short(k)];
    node.children
      ..clear()
      ..addAll(kids);
    return node;
  }

  var top = [for (final r in roots) short(r)];
  // Everything in one department: start with its own levels.
  if (top.length == 1 && !top.first.own && top.first.children.isNotEmpty) top = top.first.children;
  return top;
}

/// The chips for the chosen level: [parents] lead to it (the chosen one last when it has levels of its own), [options] are
/// what can be chosen next.
({List<LevelNode> parents, List<LevelNode> options}) levelChoices(List<LevelNode> top, int? chosen) {
  List<LevelNode>? find(List<LevelNode> nodes) {
    for (final n in nodes) {
      if (n.id == chosen) return [n];
      final below = find(n.children);
      if (below != null) return [n, ...below];
    }
    return null;
  }

  final path = chosen == null ? null : find(top);
  if (path == null) return (parents: const [], options: top);
  if (path.last.children.isNotEmpty) return (parents: path, options: path.last.children);
  final parents = path.sublist(0, path.length - 1);
  return (parents: parents, options: parents.isEmpty ? top : parents.last.children);
}

/// The server names at most this many categories; with that many there may be more it did not name.
const _serverDepartments = 8;

/// The category everything on the page belongs to: the chosen one, or the deepest one all results share. Null when the
/// results stand in different departments.
CategoryMatch? commonCategory(List<MarketplaceCategory> tree, List<SearchDepartment> departments, int? chosen) {
  final paths = categoryPaths(tree);
  if (chosen != null) return paths[chosen] == null ? null : _groceryMatch(paths[chosen]!, withLevels: false);
  if (departments.isEmpty || departments.length >= _serverDepartments) return null;
  List<MarketplaceCategory>? shared;
  for (final d in departments) {
    final p = paths[d.id];
    if (p == null) return null;
    if (shared == null) {
      shared = p;
    } else {
      var n = 0;
      while (n < shared.length && n < p.length && shared[n].id == p[n].id) {
        n++;
      }
      shared = shared.sublist(0, n);
    }
  }
  return shared == null || shared.isEmpty || shared.last.slug.isEmpty ? null : _groceryMatch(shared, withLevels: false);
}
