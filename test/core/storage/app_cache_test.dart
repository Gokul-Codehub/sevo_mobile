import 'dart:io';

import 'package:calservices_customer/core/storage/app_cache.dart';
import 'package:calservices_customer/core/storage/disk_get_cache.dart';
import 'package:calservices_customer/core/storage/video_store.dart';
import 'package:calservices_customer/features/profile/presentation/widgets/free_up_space_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

/// The phone's folders, in a folder of the test.
class _Folders extends PathProviderPlatform {
  _Folders(this.path);
  final String path;
  @override
  Future<String?> getTemporaryPath() async => path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory phone;

  setUp(() async {
    phone = await Directory.systemTemp.createTemp('sevo_cache_test');
    PathProviderPlatform.instance = _Folders(phone.path);
  });
  tearDown(() async {
    await DiskGetCache.clear(); // forgets the folder of this test
    if (await phone.exists()) await phone.delete(recursive: true);
  });

  test('a small phone keeps fewer pictures in memory than a big one, within limits', () {
    expect(AppCache.memoryLimitMb(0, 0), 80); // not known yet
    expect(AppCache.memoryLimitMb(720, 1600), 48);
    expect(AppCache.memoryLimitMb(1080, 2400), 99);
    expect(AppCache.memoryLimitMb(2560, 1600), 140);
  });

  group('banner videos', () {
    const url = 'https://media.test/a.mp4';
    VideoStore store({List<String>? asked, List<int> bytes = const [1, 2, 3], bool broken = false}) => VideoStore(
          directory: () async => Directory('${phone.path}/v'),
          wait: Duration.zero,
          download: (u, path) async {
            asked?.add(u);
            await File(path).writeAsBytes(bytes);
            if (broken) throw const SocketException('gone');
          },
        );

    test('streamed the first time, from the phone after that, also after a restart', () async {
      final asked = <String>[];
      final s = store(asked: asked);
      await s.load();
      expect(s.fileFor(url), isNull);
      await Future.wait([s.save(url), s.save(url)]);
      await s.save(url);
      expect(asked, [url]);
      expect(await s.fileFor(url)!.length(), 3);
      final again = store();
      await again.load();
      expect(again.fileFor(url), isNotNull);
      await again.forget(url);
      expect(again.fileFor(url), isNull);
    });

    test('a broken download is never played and does not stay', () async {
      final s = store(broken: true);
      await s.load();
      await s.save(url);
      expect(s.fileFor(url), isNull);
      await store().load();
      expect(await Directory('${phone.path}/v').list().isEmpty, isTrue);
    });

    test('only a few videos are kept', () async {
      final s = store();
      await s.load();
      for (var i = 0; i < 9; i++) {
        await s.save('https://media.test/$i.mp4');
      }
      expect(await Directory('${phone.path}/v').list().length, VideoStore.maxFiles);
      expect(s.fileFor('https://media.test/8.mp4'), isNotNull);
    });
  });

  test('server answers: read back whole, and the folder stays small', () async {
    await DiskGetCache.write('a', {'x': 1});
    expect((await DiskGetCache.read('a'))!.body, {'x': 1});
    for (var i = 0; i < 5; i++) {
      await DiskGetCache.write('k$i', 'y' * 1000);
    }
    await DiskGetCache.prune(maxBytes: 2500);
    final left = await Directory('${phone.path}/api_get_cache').list().length;
    expect(left, lessThanOrEqualTo(3));
  });

  test('opened invoices go after a day; other files are left alone', () async {
    final old = File('${phone.path}/invoice_1.pdf')..writeAsStringSync('x');
    old.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 2)));
    final fresh = File('${phone.path}/invoice_2.pdf')..writeAsStringSync('x');
    final other = File('${phone.path}/sevoImages.db')..writeAsStringSync('x');
    other.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 2)));
    await AppCache.instance.tidyTemporaryFiles();
    expect([old.existsSync(), fresh.existsSync(), other.existsSync()], [false, true, true]);
  });

  test('sizes are easy to read', () {
    expect([readableSize(0), readableSize(860 * 1024), readableSize(34 * 1024 * 1024), readableSize(1288490189)], ['0 KB', '860 KB', '34 MB', '1.2 GB']);
  });
}
