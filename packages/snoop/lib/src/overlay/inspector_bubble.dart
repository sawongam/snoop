import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:snoop/src/inspector_registry.dart';
import 'package:snoop/src/overlay/snoop_tab.dart';
import 'package:snoop/src/widgets/inspector_shared.dart';
import 'package:snoop/src/widgets/snoop_icon.dart';

/// The draggable edge bubble that opens the inspector, plus the undo toast
/// shown after a long-press hides it.
class InspectorBubbleLayer extends StatefulWidget {
  /// Creates the layer.
  const InspectorBubbleLayer({
    required this.isOpen,
    required this.tabs,
    required this.alignment,
    required this.startOnLeft,
    required this.onTap,
    required this.onMoved,
    super.key,
  });

  /// Whether the sheet is up; the bubble hides while it is.
  final ValueListenable<bool> isOpen;

  /// The configured tabs, read on each build for the error dot.
  final List<SnoopTab> Function() tabs;

  /// Starting vertical position, from 0.0 (top) to 1.0 (bottom).
  final double alignment;

  /// Whether the bubble starts on the left edge.
  final bool startOnLeft;

  /// Opens the sheet.
  final VoidCallback onTap;

  /// Called with the drop position after a drag snaps to an edge.
  final void Function(double alignment, bool onLeft) onMoved;

  @override
  State<InspectorBubbleLayer> createState() => _InspectorBubbleLayerState();
}

class _InspectorBubbleLayerState extends State<InspectorBubbleLayer> {
  static const double _width = 40;
  static const double _height = 48;
  static const double _gutter = 8;

  late final Listenable _changes = Listenable.merge(<Listenable>[Snoop.bubble, widget.isOpen]);

  /// Resting top-left, or `null` for the default spot.
  Offset? _position;

  /// Non-null while a finger drags the bubble.
  Offset? _drag;

  /// Shown for a few seconds after a long-press hides the bubble.
  bool _showUndo = false;
  Timer? _undoTimer;

  @override
  void dispose() {
    _undoTimer?.cancel();
    super.dispose();
  }

  void _hide() {
    Snoop.bubble.value = false;
    _undoTimer?.cancel();
    setState(() => _showUndo = true);
    _undoTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _showUndo = false);
    });
  }

  void _undo() {
    _undoTimer?.cancel();
    Snoop.bubble.value = true;
    setState(() => _showUndo = false);
  }

  /// The rectangle the bubble's top-left may occupy: the view minus system
  /// insets and keyboard, flush with the side edges.
  Rect _bounds(Size area) {
    final padding = MediaQuery.paddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final top = padding.top + _gutter;
    final right = (area.width - padding.right - _width).clamp(padding.left, double.infinity);
    final bottom =
        (area.height - (keyboard > padding.bottom ? keyboard : padding.bottom) - _gutter - _height)
            .clamp(top, double.infinity);
    return Rect.fromLTRB(padding.left, top, right, bottom);
  }

  Offset _clamp(Offset o, Rect b) =>
      Offset(o.dx.clamp(b.left, b.right), o.dy.clamp(b.top, b.bottom));

  /// Parks [o] on whichever side edge it is nearer.
  Offset _snap(Offset o, Rect b) {
    final c = _clamp(o, b);
    return Offset(c.dx - b.left <= b.right - c.dx ? b.left : b.right, c.dy);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _changes,
    builder: (context, _) {
      final visible = Snoop.bubble.value && !widget.isOpen.value;
      return Stack(
        children: <Widget>[
          if (visible) Positioned.fill(child: LayoutBuilder(builder: _buildBubble)),
          if (_showUndo && !Snoop.bubble.value) _undoToast(),
        ],
      );
    },
  );

  Widget _buildBubble(BuildContext context, BoxConstraints constraints) {
    final bounds = _bounds(constraints.biggest);
    final resting = _clamp(
      _position ??
          Offset(
            widget.startOnLeft ? bounds.left : bounds.right,
            bounds.top + bounds.height * widget.alignment,
          ),
      bounds,
    );
    final offset = _drag ?? resting;
    final onLeft = offset.dx - bounds.left <= bounds.right - offset.dx;

    return Stack(
      children: <Widget>[
        AnimatedPositioned(
          duration: _drag != null ? Duration.zero : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          left: offset.dx,
          top: offset.dy,
          child: GestureDetector(
            key: const ValueKey<String>('snoop.bubble'),
            onTap: widget.onTap,
            onLongPress: _hide,
            onPanStart: (_) => setState(() => _drag = resting),
            onPanUpdate: (d) =>
                setState(() => _drag = _clamp((_drag ?? resting) + d.delta, bounds)),
            onPanEnd: (_) {
              final position = _snap(_drag ?? resting, bounds);
              setState(() {
                _position = position;
                _drag = null;
              });
              widget.onMoved(
                bounds.height > 0 ? (position.dy - bounds.top) / bounds.height : 0,
                position.dx == bounds.left,
              );
            },
            onPanCancel: () => setState(() => _drag = null),
            child: _Bubble(
              width: _width,
              height: _height,
              onLeft: onLeft,
              dragging: _drag != null,
              tabs: widget.tabs(),
            ),
          ),
        ),
      ],
    );
  }

  Widget _undoToast() => Positioned(
    left: 16,
    right: 16,
    bottom: MediaQuery.paddingOf(context).bottom + 24,
    child: Center(
      child: Material(
        color: InspectorColors.card,
        elevation: 6,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text(
                'Snoop bubble hidden',
                style: TextStyle(color: Colors.white, fontSize: 12),
              ),
              const SizedBox(width: 8),
              TextButton(onPressed: _undo, child: const Text('UNDO')),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The bubble: an edge-docked tab, rounded only on its inward side, with an
/// error dot when anything failed.
class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.width,
    required this.height,
    required this.onLeft,
    required this.dragging,
    required this.tabs,
  });

  final double width;
  final double height;
  final bool onLeft;
  final bool dragging;
  final List<SnoopTab> tabs;

  int get _errors {
    var errors = 0;
    for (final tab in tabs) {
      errors += tab.errorCount?.call() ?? 0;
    }
    return errors;
  }

  @override
  Widget build(BuildContext context) {
    const r = Radius.circular(14);
    return Semantics(
      button: true,
      label: 'Open Snoop',
      hint: 'Long-press to hide',
      child: AnimatedScale(
        scale: dragging ? 1.06 : 1,
        duration: const Duration(milliseconds: 120),
        child: Material(
          color: InspectorColors.bubbleOf(context),
          elevation: 6,
          borderRadius: onLeft
              ? const BorderRadius.only(topRight: r, bottomRight: r)
              : const BorderRadius.only(topLeft: r, bottomLeft: r),
          child: SizedBox(
            width: width,
            height: height,
            child: ListenableBuilder(
              listenable: Listenable.merge(<Listenable>[
                Snoop.listenable,
                for (final t in tabs) t.listenable,
              ]),
              builder: (context, _) => Stack(
                children: <Widget>[
                  Center(
                    child: SnoopIcon.bug(
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                      size: 20,
                    ),
                  ),
                  if (_errors > 0)
                    Positioned(
                      top: 7,
                      right: onLeft ? 7 : null,
                      left: onLeft ? null : 7,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: InspectorColors.error,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
