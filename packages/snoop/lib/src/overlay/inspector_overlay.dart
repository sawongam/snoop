import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:snoop/src/export.dart';
import 'package:snoop/src/inspector_registry.dart';
import 'package:snoop/src/overlay/inspector_bubble.dart';
import 'package:snoop/src/overlay/inspector_panel.dart';
import 'package:snoop/src/overlay/inspector_toggle.dart';
import 'package:snoop/src/overlay/snoop_tab.dart';
import 'package:snoop/src/widgets/inspector_shared.dart';

/// Called when the user drops the bubble, with values that can be passed
/// back as [SnoopOverlay.initialBubbleAlignment] and
/// [SnoopOverlay.bubbleOnLeft] to restore the spot.
typedef SnoopBubbleMoved = void Function(double alignment, bool onLeft);

/// An in-app dev-tools overlay: a draggable edge bubble that opens the
/// inspector as a modal bottom sheet with Network, State, Logs and Routes
/// tabs.
///
/// Mount it through `MaterialApp.builder`:
///
/// ```dart
/// MaterialApp(
///   builder: (context, child) => SnoopOverlay(child: child!),
/// )
/// ```
///
/// When [enabled] is false (the default outside debug mode) it returns
/// [child] untouched, so it has no footprint in release builds.
///
/// The bubble and sheet live on the overlay's own [Navigator], above the
/// app's, so they need no navigator key, float over every route and dialog,
/// and use their own dark theme instead of the app's, tinted with the app's
/// primary color (see [accentColor]). While the sheet is open
/// the system back button closes it (or leaves a detail page) instead of
/// popping the app's route.
///
/// The bubble snaps to the nearer side edge when released and shows a red
/// dot when something failed. Long-press it, or use the switch in the panel
/// header, to hide it; [Snoop.bubble] holds that choice.
class SnoopOverlay extends StatefulWidget {
  /// Creates the overlay.
  const SnoopOverlay({
    required this.child,
    this.enabled = kDebugMode,
    this.title = 'Snoop Inspector',
    this.toggles = const <SnoopToggle>[],
    this.tabs,
    this.initialBubbleAlignment = 0.62,
    this.bubbleOnLeft = false,
    this.accentColor,
    this.onBubbleMoved,
    this.onBubbleVisibilityChanged,
    this.onExport,
    super.key,
  }) : assert(
         initialBubbleAlignment >= 0 && initialBubbleAlignment <= 1,
         'initialBubbleAlignment must be between 0.0 and 1.0',
       );

  /// The app.
  final Widget child;

  /// Whether the overlay is shown. Defaults to [kDebugMode].
  final bool enabled;

  /// Title shown at the top of the panel. Defaults to `Snoop Inspector`.
  final String title;

  /// Your own debug controls, shown in a bar at the top of the panel: a
  /// button ([SnoopToggle.action]), an on/off switch
  /// ([SnoopToggle.switcher]) or a choice of options
  /// ([SnoopSegmentedToggle]). Handy for flipping theme, locale, feature
  /// flags or a fake login while testing. Empty (the default) hides the bar.
  ///
  /// See [SnoopToggle] for how values stay in sync.
  final List<SnoopToggle> toggles;

  /// Which tabs to show, in order. `null` or empty means
  /// [SnoopTab.defaults]. Add your own [SnoopTab]s for app-specific panels.
  ///
  /// A tab whose [SnoopTab.isAvailable] returns false is hidden: the Network
  /// and State tabs stay hidden until an adapter of their kind is installed.
  final List<SnoopTab>? tabs;

  /// Where the bubble starts vertically, from `0.0` (top) to `1.0` (bottom)
  /// of the area it can move in: the screen minus the status bar, the
  /// bottom system bar or keyboard, and an 8px gutter at each end.
  ///
  /// Defaults to `0.62`, a little below the middle, clear of app bars and
  /// bottom navigation. Once the bubble has been dragged it stays where it
  /// was dropped.
  final double initialBubbleAlignment;

  /// Whether the bubble starts on the left edge instead of the right.
  final bool bubbleOnLeft;

  /// Color of the bubble and the panel's highlights. Defaults to the app's
  /// `colorScheme.primary`. Inside the dark panel it is lightened as needed
  /// to stay readable.
  final Color? accentColor;

  /// Called when the user drops the bubble after dragging it, once it has
  /// snapped to an edge. `alignment` (0.0 to 1.0) and `onLeft` match
  /// [initialBubbleAlignment] and [bubbleOnLeft], so saving them and passing
  /// them back on the next launch puts the bubble where it was left:
  ///
  /// ```dart
  /// SnoopOverlay(
  ///   initialBubbleAlignment: prefs.getDouble('snoop.y') ?? 0.62,
  ///   bubbleOnLeft: prefs.getBool('snoop.left') ?? false,
  ///   onBubbleMoved: (alignment, onLeft) {
  ///     prefs.setDouble('snoop.y', alignment);
  ///     prefs.setBool('snoop.left', onLeft);
  ///   },
  ///   child: child!,
  /// )
  /// ```
  final SnoopBubbleMoved? onBubbleMoved;

  /// Called with the new value whenever the bubble is hidden or shown: by a
  /// long-press on it, its undo toast, the switch in the panel header, or
  /// code setting [Snoop.bubble].
  ///
  /// To restore the choice on the next launch, save it here and seed
  /// [Snoop.bubble] before `runApp`.
  final ValueChanged<bool>? onBubbleVisibilityChanged;

  /// Receives files from the Export action in the panel's action bar: the
  /// recorded calls as HAR, or the whole session as JSON.
  ///
  /// Snoop has no share or file dependency, so by default an export is
  /// copied to the clipboard and echoed to the console. Hand it to the share
  /// sheet instead, e.g. with `share_plus`:
  ///
  /// ```dart
  /// SnoopOverlay(
  ///   onExport: (export) => SharePlus.instance.share(
  ///     ShareParams(
  ///       files: [XFile.fromData(utf8.encode(export.contents), mimeType: export.mimeType)],
  ///       fileNameOverrides: [export.fileName],
  ///     ),
  ///   ),
  ///   child: child!,
  /// )
  /// ```
  final SnoopExportHandler? onExport;

  /// Opens the panel of the nearest [SnoopOverlay], if any, optionally on
  /// the tab with id [tab] (`'network'`, `'state'`, `'logs'`, `'routes'` or a
  /// custom tab's id).
  static void open(BuildContext context, {String? tab}) =>
      context.findAncestorStateOfType<_SnoopOverlayState>()?._open(tab: tab);

  /// Closes the panel of the nearest [SnoopOverlay], if any.
  static void close(BuildContext context) =>
      context.findAncestorStateOfType<_SnoopOverlayState>()?._close();

  @override
  State<SnoopOverlay> createState() => _SnoopOverlayState();
}

class _SnoopOverlayState extends State<SnoopOverlay> {
  final GlobalKey _appKey = GlobalKey();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final GlobalKey<NavigatorState> _sheetNavigatorKey = GlobalKey<NavigatorState>();
  final InspectorSession _session = InspectorSession();

  /// True while the sheet is up; hides the bubble so it never sits on the
  /// inspector it opened.
  final ValueNotifier<bool> _isOpen = ValueNotifier<bool>(false);

  Route<void>? _sheetRoute;

  /// Placed on the app's top route while the sheet is open, so the system
  /// back button reaches us before it pops the app.
  LocalHistoryEntry? _backEntry;
  ModalRoute<Object?>? _backRoute;

  List<SnoopTab> get _tabs {
    final tabs = widget.tabs;
    return tabs == null || tabs.isEmpty ? SnoopTab.defaults : tabs;
  }

  @override
  void initState() {
    super.initState();
    Snoop.bubble.addListener(_bubbleVisibilityChanged);
  }

  @override
  void didUpdateWidget(SnoopOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled && !widget.enabled) _close();
  }

  @override
  void dispose() {
    Snoop.bubble.removeListener(_bubbleVisibilityChanged);
    if (_sheetRoute != null) snoopPanelOpen.value = false;
    _releaseBack();
    _session.dispose();
    _isOpen.dispose();
    super.dispose();
  }

  Future<void> _open({String? tab}) async {
    if (tab != null) _session.select(tab);
    final navigator = _navigatorKey.currentState;
    if (navigator == null || _sheetRoute != null) return;

    final route = ModalBottomSheetRoute<void>(
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: InspectorColors.panel,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      barrierLabel: 'Close Snoop',
      builder: (context) => FractionallySizedBox(
        heightFactor: 0.92,
        // Detail pages push on this navigator, so they stay inside the sheet.
        child: Navigator(
          key: _sheetNavigatorKey,
          onGenerateInitialRoutes: (_, _) => <Route<void>>[
            MaterialPageRoute<void>(
              builder: (_) => InspectorPanel(
                session: _session,
                tabs: _tabs,
                title: widget.title,
                toggles: widget.toggles,
                onClose: _close,
                onExport: _export,
              ),
            ),
          ],
        ),
      ),
    );
    _sheetRoute = route;
    _isOpen.value = true;
    snoopPanelOpen.value = true;
    _guardBack();
    try {
      await navigator.push(route);
    } finally {
      _sheetRoute = null;
      _releaseBack();
      snoopPanelOpen.value = false;
      if (mounted) _isOpen.value = false;
    }
  }

  void _close() => _navigatorKey.currentState?.popUntil((route) => route.isFirst);

  // Read `widget` at call time, like the bubble callbacks below.
  Future<void> _export(SnoopExport export) async {
    final handler = widget.onExport;
    if (handler == null) return snoopCopy(export.contents);
    await handler(export);
  }

  // Read `widget` at call time: the bubble's overlay entry is built once and
  // would otherwise keep the first callbacks.
  void _bubbleVisibilityChanged() => widget.onBubbleVisibilityChanged?.call(Snoop.bubble.value);

  void _bubbleMoved(double alignment, bool onLeft) => widget.onBubbleMoved?.call(alignment, onLeft);

  // --- System back -----------------------------------------------------------

  void _guardBack() {
    if (_backEntry != null) return;
    final route = _appTopRoute();
    if (route == null) return;
    final entry = LocalHistoryEntry(onRemove: _onBackEntryRemoved, impliesAppBarDismissal: false);
    _backEntry = entry;
    _backRoute = route;
    route.addLocalHistoryEntry(entry);
  }

  void _releaseBack() {
    final entry = _backEntry;
    final route = _backRoute;
    _backEntry = null;
    _backRoute = null;
    // The app may have navigated away from that route meanwhile.
    if (entry != null && route != null && route.isActive) entry.remove();
  }

  /// The app's navigator popped our entry: the user pressed back. Step back
  /// inside the inspector instead.
  void _onBackEntryRemoved() {
    if (_backEntry == null) return; // We removed it ourselves.
    _backEntry = null;
    _backRoute = null;
    final sheetRoute = _sheetRoute;
    if (sheetRoute == null) return;
    final sheetNavigator = _sheetNavigatorKey.currentState;
    if (sheetRoute.isCurrent && sheetNavigator != null && sheetNavigator.canPop()) {
      sheetNavigator.pop();
    } else {
      _navigatorKey.currentState?.pop();
    }
    // If the sheet is still open (we only left a detail page or a value
    // sheet), keep guarding. A closed sheet has cleared `_sheetRoute` by then.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _sheetRoute == sheetRoute) _guardBack();
    });
  }

  /// The top route of the app's navigator: the first [NavigatorState] below
  /// the app's subtree.
  ModalRoute<Object?>? _appTopRoute() {
    final root = _appKey.currentContext;
    if (root == null) return null;
    NavigatorState? navigator;
    void visit(Element element) {
      if (navigator != null) return;
      if (element is StatefulElement && element.state is NavigatorState) {
        navigator = element.state as NavigatorState;
        return;
      }
      element.visitChildren(visit);
    }

    (root as Element).visitChildren(visit);
    Route<Object?>? top;
    navigator?.popUntil((route) {
      top = route;
      return true;
    });
    return top is ModalRoute<Object?> ? top as ModalRoute<Object?> : null;
  }

  @override
  Widget build(BuildContext context) {
    final app = KeyedSubtree(key: _appKey, child: widget.child);
    if (!widget.enabled) return app;

    return Stack(
      // Explicit, so the app below keeps its own ambient directionality.
      textDirection: TextDirection.ltr,
      children: <Widget>[
        app,
        // Empty regions of the chrome have no hit target, so touches pass
        // through to the app when only the bubble is shown.
        Positioned.fill(
          child: _InspectorTheme(
            accent: widget.accentColor ?? Theme.of(context).colorScheme.primary,
            // Our navigator's "can pop" must not overwrite the app's in
            // `SystemNavigator.setFrameworkHandlesBack`.
            child: NotificationListener<NavigationNotification>(
              onNotification: (_) => true,
              // The app's HeroController belongs to the app's navigator.
              child: HeroControllerScope.none(
                child: Navigator(
                  key: _navigatorKey,
                  onGenerateInitialRoutes: (_, _) => <Route<void>>[
                    _BubbleRoute(
                      builder: (_) => InspectorBubbleLayer(
                        isOpen: _isOpen,
                        tabs: () => _tabs,
                        alignment: widget.initialBubbleAlignment,
                        startOnLeft: widget.bubbleOnLeft,
                        onTap: _open,
                        onMoved: _bubbleMoved,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The base of the overlay's navigator: a non-modal route (no barrier, so
/// touches reach the app) holding the bubble.
class _BubbleRoute extends OverlayRoute<void> {
  _BubbleRoute({required this.builder});

  final WidgetBuilder builder;

  @override
  Iterable<OverlayEntry> createOverlayEntries() => <OverlayEntry>[OverlayEntry(builder: builder)];
}

/// Supplies what the chrome needs regardless of where it is mounted: LTR
/// directionality, the inspector's dark theme tinted with [accent], and media query /
/// localizations fallbacks when used outside a `MaterialApp`.
class _InspectorTheme extends StatelessWidget {
  const _InspectorTheme({required this.accent, required this.child});

  final Color accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    Widget result = Theme(
      data: inspectorTheme(accent),
      child: Directionality(textDirection: TextDirection.ltr, child: child),
    );
    if (Localizations.of<MaterialLocalizations>(context, MaterialLocalizations) == null) {
      result = Localizations(
        locale: const Locale('en'),
        delegates: const <LocalizationsDelegate<Object?>>[
          DefaultMaterialLocalizations.delegate,
          DefaultWidgetsLocalizations.delegate,
        ],
        child: result,
      );
    }
    if (MediaQuery.maybeOf(context) == null) {
      result = MediaQuery.fromView(view: View.of(context), child: result);
    }
    return result;
  }
}
