import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/inset_group.dart';
import '../../../core/widgets/motion.dart';

/// Continue reading, at the top of a series: the page to pick up from,
/// which chapter and page it is, and how far into that chapter.
class ContinueCard extends StatelessWidget {
  const ContinueCard({
    super.key,
    required this.chapter,
    required this.page,
    required this.total,
    required this.cover,
    required this.onTap,
  });

  final String chapter;

  /// From 0.
  final int page;
  final int total;

  /// The page itself; null while it loads.
  final AssetEntity? cover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final String where = '$chapter · page ${page + 1} of $total';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Pressable(
        onTap: onTap,
        label: 'Continue reading, $where',
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: cs.groupedRow,
            borderRadius: BorderRadius.circular(AppRadii.lg),
          ),
          child: Row(
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadii.sm),
                child: SizedBox(
                  width: 56,
                  height: 56 * 4 / 3,
                  child: ColoredBox(
                    color: cs.surfaceContainerHigh,
                    child: cover == null
                        ? null
                        : Image(
                            image: AssetEntityImageProvider(
                              cover!,
                              isOriginal: false,
                              thumbnailSize: const ThumbnailSize(168, 224),
                            ),
                            fit: BoxFit.cover,
                          ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'Continue reading',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      where,
                      style: TextStyle(
                        fontSize: 13,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                      child: LinearProgressIndicator(
                        value: total <= 0 ? 0 : (page + 1) / total,
                        minHeight: 4,
                        color: cs.primary,
                        backgroundColor: cs.surfaceContainerHighest,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
