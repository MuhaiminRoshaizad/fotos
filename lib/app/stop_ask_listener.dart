import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/platform/native_channel.dart';
import '../features/albums/presentation/albums_providers.dart'
    show nativeChannelProvider;
import 'router.dart' show rootNavigatorKey;

/// Hears a notification's Stop... and asks in fotos whether to stop the
/// work it belongs to: an open dialog for it turns to the question, or one
/// opens on it. If the work has ended by the time fotos is up, nothing is
/// asked.
///
/// Android brings fotos up for it whatever state it was in: on screen, in
/// the background (onNewIntent, as [event]), or not running at all
/// ([launchMethod], read once at startup, after the work in progress has
/// been picked up from Android).
class StopAskListener extends ConsumerStatefulWidget {
  const StopAskListener({
    super.key,
    required this.event,
    required this.launchMethod,
    required this.ready,
    required this.running,
    required this.isOpen,
    required this.turnOpen,
    required this.route,
    required this.child,
  });

  /// The event Android sends when fotos was already running.
  final String event;

  /// Asked once at startup: whether fotos was opened by the Stop....
  final String launchMethod;

  /// Completes once fotos knows what Android was doing when it started.
  final Future<void> Function(WidgetRef ref) ready;

  /// Whether the work is still running.
  final bool Function(WidgetRef ref) running;

  /// Whether the work's dialog is open, and how to turn it to the question.
  final bool Function() isOpen;
  final void Function(WidgetRef ref) turnOpen;

  /// The work's dialog, opened on the question.
  final Route<void> Function(BuildContext context) route;

  final Widget child;

  @override
  ConsumerState<StopAskListener> createState() => _StopAskListenerState();
}

class _StopAskListenerState extends ConsumerState<StopAskListener> {
  StreamSubscription<Object?>? _sub;

  /// A request is being answered: a second tap meanwhile must not open a
  /// second dialog.
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final NativeChannel native = ref.read(nativeChannelProvider);
    _sub = native.events(widget.event).listen((_) => _ask());
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (await native.invoke<bool>(widget.launchMethod) ?? false) {
          await _ask();
        }
      } on PlatformException {
        // Opened some other way.
      } on MissingPluginException {
        // Widget tests run without the Android side.
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _ask() async {
    if (_busy) return;
    _busy = true;
    try {
      // Opened from cold, fotos first learns what Android is doing.
      await widget.ready(ref);
      final NavigatorState? root = await _root();
      if (!mounted || root == null) return;
      // Ended while fotos came up: there is nothing left to stop.
      if (!widget.running(ref)) return;
      if (widget.isOpen()) {
        widget.turnOpen(ref);
        return;
      }
      unawaited(root.push(widget.route(root.context)));
      // Held until the dialog has been built and counts as open.
      await SchedulerBinding.instance.endOfFrame;
    } finally {
      _busy = false;
    }
  }

  /// The app's navigator, waiting out the first frames of a cold start
  /// (up to five seconds) until it exists.
  Future<NavigatorState?> _root() async {
    for (int i = 0; i < 100; i++) {
      final NavigatorState? root = rootNavigatorKey.currentState;
      if (root != null) return root;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
