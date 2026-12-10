import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:photo_manager/photo_manager.dart';

import '../platform/native_channel.dart';

/// A small picture of a photo or video from Android's own thumbnail store.
///
/// photo_manager decodes each thumbnail from the original file, about a
/// second per video, in one queue for the whole app that never drops a
/// request, so after a scrub the screen left on waited behind every tile
/// passed (9 s on Photos, two minutes on Videos). Android keeps these
/// pictures ready and returns one in about 20 ms. photo_manager remains
/// the fallback for an item Android has none for.
@immutable
class MediaThumbProvider extends ImageProvider<MediaThumbProvider> {
  const MediaThumbProvider(this.asset, this.px);

  final AssetEntity asset;

  /// The size asked for, in physical pixels; Android may give less.
  final int px;

  @override
  Future<MediaThumbProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<MediaThumbProvider>(this);

  @override
  ImageStreamCompleter loadImage(
    MediaThumbProvider key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(_load(decode));

  Future<ImageInfo> _load(ImageDecoderCallback decode) async {
    final Uint8List? bytes =
        await _stored() ??
        await asset.thumbnailDataWithSize(ThumbnailSize.square(px));
    if (bytes == null) throw StateError('No thumbnail for ${asset.id}');
    final ui.Codec codec = await decode(
      await ui.ImmutableBuffer.fromUint8List(bytes),
    );
    return ImageInfo(image: (await codec.getNextFrame()).image);
  }

  /// Android's picture, or null when it has none or the call fails.
  Future<Uint8List?> _stored() async {
    try {
      return await const NativeChannel().mediaThumbnail(
        asset.id,
        video: asset.type == AssetType.video,
        px: px,
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  // An edited file keeps its id, so the time it changed is part of the key.
  @override
  bool operator ==(Object other) =>
      other is MediaThumbProvider &&
      other.asset.id == asset.id &&
      other.asset.modifiedDateSecond == asset.modifiedDateSecond &&
      other.px == px;

  @override
  int get hashCode => Object.hash(asset.id, asset.modifiedDateSecond, px);
}

/// Builds [child] once this has stayed on screen for [delay], or straight
/// away when [provider]'s picture is already decoded, so tiles a scroll
/// only passes over never ask for one.
class AfterSettle extends StatefulWidget {
  const AfterSettle({
    super.key,
    required this.provider,
    required this.child,
    this.delay = const Duration(milliseconds: 150),
  });

  final ImageProvider<Object> provider;
  final Widget child;
  final Duration delay;

  @override
  State<AfterSettle> createState() => _AfterSettleState();
}

class _AfterSettleState extends State<AfterSettle> {
  Timer? _wait;
  late bool _settled = PaintingBinding.instance.imageCache.containsKey(
    widget.provider,
  );

  @override
  void initState() {
    super.initState();
    if (!_settled) {
      _wait = Timer(widget.delay, () => setState(() => _settled = true));
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _settled ? widget.child : const SizedBox.expand();
}
