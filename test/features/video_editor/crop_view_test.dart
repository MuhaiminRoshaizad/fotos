import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/features/video_editor/domain/crop_box.dart';
import 'package:fotos/features/video_editor/presentation/crop_tools.dart';
import 'package:fotos/features/video_editor/presentation/crop_view.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// A 3840 x 2160 video that never plays.
class _FakePlatform extends VideoPlayerPlatform {
  final Map<int, StreamController<VideoEvent>> events =
      <int, StreamController<VideoEvent>>{};

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    events[0] = StreamController<VideoEvent>();
    scheduleMicrotask(
      () => events[0]!.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 6),
          size: const Size(3840, 2160),
        ),
      ),
    );
    return 0;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => events[playerId]!.stream;

  @override
  Future<void> dispose(int playerId) async {}

  @override
  Future<void> pause(int playerId) async {}

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(color: Colors.blueGrey);
}

void main() {
  late VideoPlayerController c;

  setUp(() async {
    VideoPlayerPlatform.instance = _FakePlatform();
    c = VideoPlayerController.networkUrl(Uri.parse('https://x.invalid/a.mp4'));
    await c.initialize();
  });

  tearDown(() => c.dispose());

  Future<List<CropBox>> pumpCrop(
    WidgetTester tester, {
    CropBox box = CropBox.whole,
    CropShape shape = CropShape.freeform,
  }) async {
    final List<CropBox> seen = <CropBox>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 400,
            height: 400,
            child: StatefulBuilder(
              builder: (BuildContext context, StateSetter set) => CropView(
                controller: c,
                box: box,
                shape: shape,
                onChanged: (CropBox b) {
                  seen.add(b);
                  set(() => box = b);
                },
              ),
            ),
          ),
        ),
      ),
    );
    return seen;
  }

  /// Where the picture sits: 360 wide at 16:9 inside the view's margins.
  Rect frame(WidgetTester tester) {
    final Offset o = tester.getTopLeft(find.byType(CropView));
    // Margins 20 left and right, 12 top and 44 bottom of a 400 x 400 view.
    const double w = 360;
    const double h = w * 9 / 16;
    return Rect.fromLTWH(o.dx + 20, o.dy + 12 + (344 - h) / 2, w, h);
  }

  testWidgets('the saved size shows under the picture', (
    WidgetTester tester,
  ) async {
    await pumpCrop(tester);
    expect(find.text('3840 × 2160'), findsOneWidget);
  });

  testWidgets('dragging the bottom right corner in shrinks the box from '
      'that corner', (WidgetTester tester) async {
    final List<CropBox> seen = await pumpCrop(tester);
    final Rect f = frame(tester);
    await tester.dragFrom(
      f.bottomRight - const Offset(4, 4),
      const Offset(-90, -50),
    );
    await tester.pump();
    final Rect r = seen.last.rect;
    expect(r.topLeft, Offset.zero);
    expect(r.right, closeTo(0.75, 0.02));
    expect(r.bottom, lessThan(0.8));
    expect(
      find.text('2880 × ${(r.bottom * 2160 / 2).round() * 2}'),
      findsOneWidget,
    );
  });

  testWidgets('dragging inside moves the box; outside it does nothing', (
    WidgetTester tester,
  ) async {
    final List<CropBox> seen = await pumpCrop(
      tester,
      box: const CropBox(Rect.fromLTRB(0.25, 0.25, 0.75, 0.75)),
    );
    final Rect f = frame(tester);
    await tester.dragFrom(f.center, const Offset(36, 0));
    await tester.pump();
    expect(seen.last.rect.left, closeTo(0.35, 0.01));
    expect(seen.last.rect.width, closeTo(0.5, 1e-9));

    seen.clear();
    await tester.dragFrom(f.topLeft + const Offset(2, 2), const Offset(20, 0));
    await tester.pump();
    expect(seen, isEmpty);
  });

  testWidgets('with a shape held, a side moves the box instead of '
      'stretching it', (WidgetTester tester) async {
    final List<CropBox> seen = await pumpCrop(
      tester,
      box: CropBox.whole.fit(1, 16 / 9),
      shape: CropShape.square,
    );
    final Rect f = frame(tester);
    // The square's right side, half way down: it is 9/16 of the width,
    // centred.
    final double x = f.left + f.width * (0.5 + 9 / 32);
    await tester.dragFrom(Offset(x - 6, f.center.dy), const Offset(-30, 0));
    await tester.pump();
    final Rect r = seen.last.rect;
    expect(r.width * 16 / 9 / r.height, closeTo(1, 1e-9));
    expect(r.center.dx, lessThan(0.5));
  });

  testWidgets('the shape chips pick a shape, and Reset waits for a crop', (
    WidgetTester tester,
  ) async {
    CropShape? picked;
    bool reset = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: CropTools(
            shape: CropShape.freeform,
            canReset: false,
            onShape: (CropShape s) => picked = s,
            onReset: () => reset = true,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Square'));
    expect(picked, CropShape.square);
    await tester.tap(find.text('Reset'));
    expect(reset, isFalse);
  });

  testWidgets('the tabs switch between Trim and Crop', (
    WidgetTester tester,
  ) async {
    EditorMode? mode;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditorTabs(
            mode: EditorMode.trim,
            onChanged: (EditorMode m) => mode = m,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Crop'));
    expect(mode, EditorMode.crop);
  });
}
