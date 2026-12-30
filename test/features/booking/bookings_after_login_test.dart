import 'package:calservices_customer/core/errors/api_error.dart';
import 'package:calservices_customer/core/network/api_client.dart';
import 'package:calservices_customer/features/auth/domain/auth_models.dart';
import 'package:calservices_customer/features/auth/domain/auth_notifier.dart';
import 'package:calservices_customer/features/booking/data/booking_repository.dart';
import 'package:calservices_customer/features/booking/domain/booking_models.dart';
import 'package:calservices_customer/features/booking/domain/booking_providers.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Bookings extends BookingRepository {
  _Bookings() : super(api: ApiClient.withDio(Dio()));
  int asked = 0;

  /// How many times the server refuses before it answers.
  int refusals = 0;

  @override
  Future<Result<List<Booking>>> getMyBookings({String? statusFilter}) async {
    asked++;
    return refusals-- > 0 ? const Failure(UnauthorizedError()) : const Success(<Booking>[]);
  }
}

final _who = StateProvider<UserProfile?>((ref) => null);
final _starting = StateProvider<bool>((ref) => false);

void main() {
  late _Bookings repo;
  late ProviderContainer c;

  setUp(() {
    repo = _Bookings();
    c = ProviderContainer(overrides: [
      bookingRepositoryProvider.overrideWithValue(repo),
      currentUserProvider.overrideWith((ref) => ref.watch(_who)),
      authLoadingProvider.overrideWith((ref) => ref.watch(_starting)),
    ]);
    addTearDown(c.dispose);
    c.listen(myBookingsProvider(null), (_, __) {}); // the app-wide watcher
  });

  const asha = UserProfile(id: 7, phone: '9876543210');

  test('a guest is not refused by the server, and after the login the list is loaded by itself', () async {
    expect(await c.read(myBookingsProvider(null).future), isEmpty);
    expect(repo.asked, 0);
    c.read(_who.notifier).state = asha;
    await c.read(myBookingsProvider(null).future);
    expect(repo.asked, 1);
    expect(c.read(myBookingsProvider(null)).hasError, isFalse);
  });

  test('while the app is still finding out who it is, the page waits instead of showing an error', () async {
    c.read(_starting.notifier).state = true;
    await Future<void>.delayed(Duration.zero);
    expect(c.read(myBookingsProvider(null)).isLoading, isTrue);
    c.read(_who.notifier).state = asha;
    c.read(_starting.notifier).state = false;
    await c.read(myBookingsProvider(null).future);
    expect(repo.asked, 1);
  });

  test('one refusal right after an update is tried again quietly', () async {
    repo.refusals = 1;
    c.read(_who.notifier).state = asha;
    await c.read(myBookingsProvider(null).future);
    expect(repo.asked, 2);
  });

  test('another customer on the same phone gets their own list', () async {
    c.read(_who.notifier).state = asha;
    await c.read(myBookingsProvider(null).future);
    c.read(_who.notifier).state = const UserProfile(id: 8, phone: '9876500000');
    await c.read(myBookingsProvider(null).future);
    expect(repo.asked, 2);
  });
}
