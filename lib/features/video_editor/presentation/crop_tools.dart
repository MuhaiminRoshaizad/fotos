import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/motion.dart';
import '../domain/crop_box.dart';
import 'cut_timeline_painter.dart' show editYellow;
import 'editor_controls.dart' show EditorButton;

/// What the editor's bottom half is working on.
enum EditorMode { trim, crop }

/// Under the picture while cropping: the shapes, a hint, and Reset.
class CropTools extends StatelessWidget {
  const CropTools({
    super.key,
    required this.shape,
    required this.canReset,
    required this.onShape,
    required this.onReset,
  });

  final CropShape shape;
  final bool canReset;
  final ValueChanged<CropShape> onShape;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              children: <Widget>[
                for (final CropShape s in CropShape.values)
                  Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.sm),
                    child: _ShapeChip(
                      shape: s,
                      on: s == shape,
                      onTap: () => onShape(s),
                    ),
                  ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.sm,
            ),
            child: Text(
              'Drag a corner or a side to crop. Drag inside the box to move '
              'it. The crop applies to the whole video.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white60, fontSize: 13),
            ),
          ),
          EditorButton(
            icon: CupertinoIcons.arrow_counterclockwise,
            label: 'Reset',
            onTap: canReset ? onReset : null,
          ),
        ],
      ),
    );
  }
}

class _ShapeChip extends StatelessWidget {
  const _ShapeChip({
    required this.shape,
    required this.on,
    required this.onTap,
  });

  final CropShape shape;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Duration d = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : AppMotion.short;
    return Semantics(
      selected: on,
      child: Pressable(
        label: shape.label,
        onTap: onTap,
        child: AnimatedContainer(
          duration: d,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          height: 36,
          decoration: BoxDecoration(
            color: on ? Colors.white : const Color(0xFF2C2C2E),
            borderRadius: BorderRadius.circular(AppRadii.pill),
          ),
          child: AnimatedDefaultTextStyle(
            duration: d,
            style: TextStyle(
              color: on ? Colors.black : Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
            child: Text(shape.label),
          ),
        ),
      ),
    );
  }
}

/// Trim and Crop along the bottom, as in the iPhone Photos editor. The
/// one being worked on is yellow; the other stays white and dim.
class EditorTabs extends StatelessWidget {
  const EditorTabs({super.key, required this.mode, required this.onChanged});

  final EditorMode mode;
  final ValueChanged<EditorMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          _Tab(
            icon: CupertinoIcons.film,
            label: 'Trim',
            on: mode == EditorMode.trim,
            onTap: () => onChanged(EditorMode.trim),
          ),
          const SizedBox(width: AppSpacing.xxl),
          _Tab(
            icon: CupertinoIcons.crop,
            label: 'Crop',
            on: mode == EditorMode.crop,
            onTap: () => onChanged(EditorMode.crop),
          ),
        ],
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.icon,
    required this.label,
    required this.on,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: on,
      child: Pressable(
        label: label,
        onTap: onTap,
        minSize: const Size(72, 52),
        child: TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: on ? editYellow : Colors.white60),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : AppMotion.short,
          builder: (BuildContext context, Color? c, Widget? _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: AppIconSize.standard, color: c),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  color: c,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
