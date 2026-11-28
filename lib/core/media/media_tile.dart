import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';

import '../format/formatters.dart';
import '../theme/app_tokens.dart';
import '../widgets/corner_badge.dart';
import '../widgets/select_check.dart';
import 'media_flight.dart';
import 'motion_name.dart';
import 'video_length.dart';

/// Thumbnail sizes are bucketed so the same decode serves every grid level.
int thumbnailPixels(double logicalWidth, double devicePixelRatio) {
  final double px = logicalWidth * devicePixelRatio;
  if (px <= 160) return 160;
  if (px <= 256) return 256;
  return 384;
}

/// One square in a media grid: the thumbnail, a length badge on videos, a
/// heart on favourites, the file's [size] in a list sorted by size and,
/// while selecting, a check circle.
class MediaTile extends StatelessWidget {
  const MediaTile({
    super.key,
    required this.asset,
    required this.heroTag,
    this.selecting = false,
    this.selected = false,
    this.size,
  });

  final AssetEntity asset;
  final String heroTag;
  final bool selecting;
  final bool selected;

  /// Bytes, shown above the length badge; null shows no size.
  final int? size;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool video = asset.type == AssetType.video;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final int px = thumbnailPixels(
          c.maxWidth,
          MediaQuery.devicePixelRatioOf(context),
        );
        final Widget image = Image(
          image: AssetEntityImageProvider(
            asset,
            isOriginal: false,
            thumbnailSize: ThumbnailSize.square(px),
          ),
          fit: BoxFit.cover,
          gaplessPlayback: true,
          frameBuilder: (_, Widget child, int? frame, bool sync) {
            if (sync) return child;
            return AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: AppMotion.short,
              child: child,
            );
          },
          errorBuilder: (_, _, _) => Center(
            child: Icon(
              CupertinoIcons.exclamationmark_triangle,
              size: AppIconSize.dense,
              color: cs.onSurfaceVariant,
            ),
          ),
        );
        return Semantics(
          button: true,
          selected: selecting ? selected : null,
          label:
              '${video ? 'Video' : 'Photo'}, ${Fmt.date(asset.createDateTime)} '
              '${Fmt.time(asset.createDateTime)}'
              '${asset.isFavorite ? ', favourite' : ''}'
              '${size == null ? '' : ', ${Fmt.size(size!)}'}',
          excludeSemantics: true,
          child: ColoredBox(
            color: selected ? cs.primaryContainer : cs.surfaceContainerHigh,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                AnimatedScale(
                  scale: selected ? 0.84 : 1,
                  duration: AppMotion.short,
                  curve: AppMotion.emphasized,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      selected ? AppRadii.md : 0,
                    ),
                    child: Hero(
                      tag: heroTag,
                      createRectTween: mediaFlightTween,
                      flightShuttleBuilder: mediaFlightShuttle(asset),
                      child: image,
                    ),
                  ),
                ),
                // The size stacks above the length, so neither covers the
                // other on a narrow tile or an hour-long video.
                if (video || size != null)
                  Positioned(
                    right: 4,
                    bottom: 4,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      spacing: 2,
                      children: <Widget>[
                        if (size != null) CornerBadge(text: Fmt.size(size!)),
                        if (video)
                          VideoLengthText(
                            asset,
                            builder: (_, String length) => CornerBadge(
                              icon: CupertinoIcons.play_fill,
                              text: length,
                            ),
                          ),
                      ],
                    ),
                  ),
                if (!video && !selecting && looksLikeMotionPhoto(asset.title))
                  const Positioned(
                    right: 5,
                    top: 5,
                    child: Icon(
                      CupertinoIcons.smallcircle_circle,
                      size: AppIconSize.badge,
                      color: Colors.white,
                      semanticLabel: 'Motion Photo',
                      shadows: <Shadow>[
                        Shadow(blurRadius: 3, color: Colors.black87),
                      ],
                    ),
                  ),
                if (asset.isFavorite)
                  const Positioned(
                    left: 4,
                    bottom: 4,
                    child: Icon(
                      CupertinoIcons.heart_fill,
                      size: AppIconSize.badge,
                      color: Colors.white,
                      shadows: <Shadow>[
                        Shadow(blurRadius: 3, color: Colors.black54),
                      ],
                    ),
                  ),
                if (selecting)
                  Positioned(
                    left: 6,
                    top: 6,
                    child: SelectCheck(selected: selected),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
