import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/media_thumb.dart';
import 'package:fotos/core/media/media_tile.dart';
import 'package:photo_manager/photo_manager.dart';

const MethodChannel _native = MethodChannel('my.minned.fotos/native');
const MethodChannel _plugin = MethodChannel('com.fluttercandies/photo_manager');

AssetEntity _item(String id, {int type = 1, int modified = 1}) => AssetEntity(
  id: id,
  typeInt: type,
  width: 1000,
  height: 1000,
  duration: type == 2 ? 5 : 0,
  title: type == 2 ? '$id.mp4' : '$id.jpg',
  modifiedDateSecond: modified,
);

Widget _tile(AssetEntity a) => MaterialApp(
  home: Center(
    child: SizedBox.square(
      dimension: 100,
      child: MediaTile(asset: a, heroTag: 'tile-${a.id}'),
    ),
  ),
);

void main() {
  late List<MethodCall> native;
  late List<MethodCall> plugin;
  bool thumb(MethodCall c) => c.method.toLowerCase().contains('thumb');

  setUp(() {
    native = <MethodCall>[];
    plugin = <MethodCall>[];
    final TestDefaultBinaryMessenger m =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(_native, (MethodCall c) async {
      native.add(c);
      return null;
    });
    m.setMockMethodCallHandler(_plugin, (MethodCall c) async {
      plugin.add(c);
      return null;
    });
    addTearDown(() {
      m.setMockMethodCallHandler(_native, null);
      m.setMockMethodCallHandler(_plugin, null);
    });
  });

  testWidgets('a tile scrolled past within 0.15 s asks for no picture', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_tile(_item('1')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 300));
    expect(native.where(thumb), isEmpty);
    expect(plugin.where(thumb), isEmpty);
  });

  testWidgets('a tile that stays asks Android for its stored thumbnail, '
      'and photo_manager only when Android has none', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_tile(_item('42', type: 2)));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    final List<MethodCall> asked = native.where(thumb).toList();
    expect(asked, hasLength(1));
    expect(asked.single.method, 'mediaThumbnail');
    expect(asked.single.arguments, <String, Object>{
      'id': '42',
      'video': true,
      'px': thumbnailPixels(100, tester.view.devicePixelRatio),
    });
    expect(plugin.where(thumb), hasLength(1));
  });

  test('an edited file is a new picture', () {
    expect(
      MediaThumbProvider(_item('7'), 256),
      MediaThumbProvider(_item('7'), 256),
    );
    expect(
      MediaThumbProvider(_item('7'), 256),
      isNot(MediaThumbProvider(_item('7', modified: 2), 256)),
    );
  });
}
