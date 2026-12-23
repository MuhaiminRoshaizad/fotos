import 'package:flutter/gestures.dart'
    show HitTestEntry, HitTestResult, HitTestTarget;
import 'package:flutter/rendering.dart' show RenderMetaData;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../haptics/app_haptics.dart';
import 'selection.dart';

/// Marks one selectable tile or row, so [SweepSelect] can tell which item
/// a finger is over.
class SweepTarget extends StatelessWidget {
  const SweepTarget({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      MetaData(metaData: _SweepId(id), child: child);
}

class _SweepId {
  const _SweepId(this.id);
  final String id;
}

/// Hold and drag across the [SweepTarget]s under [child] to select them,
/// while [active]. Every item between the one held and the one under the
/// finger is set, so a quick drag can't skip any; dragging back undoes the
/// overshoot. Starting on a selected item takes items out instead.
///
/// The photo grid has its own version in `MediaGrid`, which works by index.
class SweepSelect extends ConsumerStatefulWidget {
  const SweepSelect({
    super.key,
    required this.active,
    required this.order,
    required this.child,
  });

  /// True while this page is selecting. A hold before that is the tiles'
  /// own (a preview menu, or starting to select).
  final bool active;

  /// The selectable ids in the order they are laid out.
  final List<String> order;

  final Widget child;

  @override
  ConsumerState<SweepSelect> createState() => SweepSelectState();
}

class SweepSelectState extends ConsumerState<SweepSelect> {
  String? _anchor;
  bool _to = true;
  Set<String> _base = const <String>{};
  int _swept = 0;

  String? _idAt(Offset global) {
    final HitTestResult result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      result,
      global,
      View.of(context).viewId,
    );
    for (final HitTestEntry<HitTestTarget> e in result.path) {
      final HitTestTarget t = e.target;
      if (t is RenderMetaData && t.metaData is _SweepId) {
        return (t.metaData as _SweepId).id;
      }
    }
    return null;
  }

  /// Starts a sweep on the item at [global].
  void start(Offset global) {
    final String? id = _idAt(global);
    if (id != null) begin(id);
  }

  /// Starts a sweep on [id]. Public for gestures of a page's own, such as
  /// dragging down the Files list's tick column, which only registers once
  /// the finger has already moved on.
  void begin(String id) {
    _anchor = id;
    _base = Set<String>.of(ref.read(selectionProvider).ids);
    _to = !_base.contains(id);
    _swept = 0;
    _over(id);
  }

  void move(Offset global) {
    if (_anchor == null) return;
    final String? id = _idAt(global);
    if (id != null) _over(id);
  }

  void end() => _anchor = null;

  void _over(String id) {
    final List<String> order = widget.order;
    final int a = order.indexOf(_anchor!);
    final int b = order.indexOf(id);
    if (a < 0 || b < 0) return;
    final List<String> range = order.sublist(
      a < b ? a : b,
      (a < b ? b : a) + 1,
    );
    if (range.length != _swept) {
      _swept = range.length;
      AppHaptics.tick();
    }
    ref
        .read(selectionProvider.notifier)
        .setIds(
          _to
              ? <String>{..._base, ...range}
              : (Set<String>.of(_base)..removeAll(range)),
        );
  }

  @override
  Widget build(BuildContext context) {
    final bool on = widget.active;
    // Always present, so starting to select doesn't rebuild the page under
    // a new parent.
    return GestureDetector(
      onLongPressStart: on
          ? (LongPressStartDetails d) => start(d.globalPosition)
          : null,
      onLongPressMoveUpdate: on
          ? (LongPressMoveUpdateDetails d) => move(d.globalPosition)
          : null,
      onLongPressEnd: on ? (_) => end() : null,
      child: widget.child,
    );
  }
}
