import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/platform/native_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel channel = MethodChannel('my.minned.fotos/native');
  final List<int> sizes = <int>[];
  // The second batch of a request can be declined while the first went
  // through; which batch says no is set per test.
  int? decline;

  setUp(() {
    sizes.clear();
    decline = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          final List<Object?> ids = (call.arguments as Map)['ids'] as List;
          sizes.add(ids.length);
          // Android 16 throws for more than 2000 uris in one request.
          if (ids.length > 2000) {
            throw PlatformException(code: 'trash_failed');
          }
          final bool ok = sizes.length != decline;
          return switch (call.method) {
            'setTrashed' => ok ? ids : <Object?>[],
            _ => ok,
          };
        });
  });

  List<String> ids(int n) => <String>[for (int i = 0; i < n; i++) '$i'];
  List<bool> photos(int n) => List<bool>.filled(n, false);

  test('trashing 4500 items sends batches of at most 2000', () async {
    final List<String> done = await const NativeChannel().setTrashed(
      ids(4500),
      photos(4500),
      value: true,
    );
    expect(sizes, <int>[2000, 2000, 500]);
    expect(done, ids(4500));
  });

  test('a declined batch stops there and reports what went', () async {
    decline = 2;
    final List<String> done = await const NativeChannel().setTrashed(
      ids(4500),
      photos(4500),
      value: true,
    );
    expect(sizes, <int>[2000, 2000]);
    expect(done, ids(2000));
  });

  test('favourite and delete forever batch too', () async {
    expect(
      await const NativeChannel().favourite(
        ids(2001),
        photos(2001),
        value: true,
      ),
      isTrue,
    );
    expect(sizes, <int>[2000, 1]);
    sizes.clear();
    expect(
      await const NativeChannel().deleteForever(ids(2500), photos(2500)),
      isTrue,
    );
    expect(sizes, <int>[2000, 500]);
  });
}
