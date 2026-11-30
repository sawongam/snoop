import 'package:flutter/material.dart';
import 'package:snoop/src/export.dart';
import 'package:snoop/src/inspector_registry.dart';
import 'package:snoop/src/overlay/inspector_toggle.dart';
import 'package:snoop/src/overlay/snoop_tab.dart';
import 'package:snoop/src/version.dart';
import 'package:snoop/src/widgets/inspector_shared.dart';
import 'package:snoop/src/widgets/live_builder.dart';
import 'package:snoop/src/widgets/snoop_icon.dart';

/// Panel state that outlives the sheet, so closing and reopening it keeps the
/// selected tab and each tab's search.
class InspectorSession extends ChangeNotifier {
  /// Id of the selected tab, or `null` for the first one.
  String? tab;
  final Map<String, TextEditingController> _queries = <String, TextEditingController>{};

  /// Ids of the tabs whose search field is shown.
  final Set<String> searchOpen = <String>{};

  // Tabs whose search was just opened by a tap. Only those take focus, so
  // reopening the sheet with search still shown doesn't pop the keyboard.
  final Set<String> _focusSearch = <String>{};

  /// The search text of [tab], kept across sheet openings.
  TextEditingController query(String tab) => _queries.putIfAbsent(tab, TextEditingController.new);

  /// Selects the tab with id [value].
  void select(String value) {
    tab = value;
    notifyListeners();
  }

  /// Shows or hides [tab]'s search field.
  void toggleSearch(String tab) {
    if (searchOpen.remove(tab)) {
      _focusSearch.remove(tab);
    } else {
      searchOpen.add(tab);
      _focusSearch.add(tab);
    }
    notifyListeners();
  }

  /// Whether [tab]'s search field should take focus when it mounts. Consumes
  /// the request, so only the first build after a tap gets it.
  bool takeSearchFocus(String tab) => _focusSearch.remove(tab);

  @override
  void dispose() {
    for (final controller in _queries.values) {
      controller.dispose();
    }
    super.dispose();
  }
}

/// The inspector sheet's content: header, toggles, tab switcher, search and
/// the selected tab's page.
class InspectorPanel extends StatelessWidget {
  /// Creates the panel.
  const InspectorPanel({
    required this.session,
    required this.tabs,
    required this.title,
    required this.toggles,
    required this.onClose,
    required this.onExport,
    super.key,
  });

  /// Selected tab and searches, kept while the sheet is closed.
  final InspectorSession session;

  /// Every configured tab; unavailable ones are hidden.
  final List<SnoopTab> tabs;

  /// Shown in the header.
  final String title;

  /// Shown in a bar under the header when not empty.
  final List<SnoopToggle> toggles;

  /// Closes the sheet.
  final VoidCallback onClose;

  /// Receives the export menu's files.
  final SnoopExportHandler onExport;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: InspectorColors.panel,
    body: SafeArea(
      top: false,
      child: ListenableBuilder(
        listenable: session,
        builder: (context, _) => LiveBuilder(
          listenable: Listenable.merge(<Listenable>[
            Snoop.listenable,
            for (final t in tabs) t.listenable,
          ]),
          builder: (context) => _build(context, <SnoopTab>[
            for (final t in tabs)
              if (t.available) t,
          ]),
        ),
      ),
    ),
  );

  Widget _build(BuildContext context, List<SnoopTab> visible) {
    // Logs and Routes are always available, so this only empties when every
    // tab passed in is unavailable; fall back to showing them all.
    final tabs = visible.isEmpty ? this.tabs : visible;
    // A selected tab that disappeared falls back to the first visible one.
    final tab = tabs.firstWhere((t) => t.id == session.tab, orElse: () => tabs.first);
    final query = session.query(tab.id);
    final showsSearch = session.searchOpen.contains(tab.id) || query.text.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _Header(
          title: title,
          showsSearch: showsSearch,
          onSearch: () => session.toggleSearch(tab.id),
          onExport: onExport,
          onClose: onClose,
        ),
        const Divider(height: 1, color: InspectorColors.divider),
        if (toggles.isNotEmpty) InspectorToggleBar(toggles: toggles),
        if (tabs.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: InspectorSegmented<String>(
              expand: true,
              value: tab.id,
              segments: <(String, String)>[for (final t in tabs) (t.id, t.title)],
              onChanged: session.select,
            ),
          ),
        if (showsSearch)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: InspectorSearchField(
              // Keyed per tab so switching tabs moves focus to a fresh field.
              key: ValueKey<String>(tab.id),
              controller: query,
              hint: tab.searchHint,
              autofocus: session.takeSearchFocus(tab.id) && query.text.isEmpty,
            ),
          ),
        const SizedBox(height: 6),
        const Divider(height: 1, color: InspectorColors.divider),
        Expanded(
          // Every tab stays mounted so switching keeps its scroll and
          // state; only the visible one updates live.
          child: IndexedStack(
            index: tabs.indexOf(tab),
            children: <Widget>[
              for (final t in tabs)
                TickerMode(
                  key: ValueKey<String>(t.id),
                  enabled: t == tab,
                  child: Builder(builder: (context) => t.builder(context, session.query(t.id))),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The bug, title, the bubble switch, search, clear all, more, close.
class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.showsSearch,
    required this.onSearch,
    required this.onExport,
    required this.onClose,
  });

  final String title;
  final bool showsSearch;
  final VoidCallback onSearch;
  final SnoopExportHandler onExport;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 6, 4, 4),
    child: Row(
      children: <Widget>[
        // The title takes all the room the actions leave, truncating only
        // when there is truly none.
        Expanded(
          child: Row(
            children: <Widget>[
              // Lit while the bubble is showing, like the switch beside the title.
              ValueListenableBuilder<bool>(
                valueListenable: Snoop.bubble,
                builder: (context, isOn, _) => SnoopIcon.bug(
                  size: 17,
                  color: isOn ? InspectorColors.accentOf(context) : Colors.white38,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const _BubbleSwitch(),
            ],
          ),
        ),
        inspectorGlyph(
          icon: const SnoopIcon.search(),
          tooltip: 'Search',
          active: showsSearch,
          onTap: onSearch,
        ),
        LiveBuilder(
          listenable: Snoop.listenable,
          builder: (context) => inspectorGlyph(
            icon: const SnoopIcon.trash(),
            tooltip: 'Clear all records',
            onTap: Snoop.hasRecords ? Snoop.clearAll : null,
          ),
        ),
        _MoreMenu(onExport: onExport),
        inspectorGlyph(icon: const Icon(Icons.close), tooltip: 'Close', onTap: onClose),
      ],
    ),
  );
}

enum _ExportKind { har, session }

/// The header's overflow menu: the calls as HAR or everything as JSON,
/// handed to [SnoopOverlay.onExport].
class _MoreMenu extends StatelessWidget {
  const _MoreMenu({required this.onExport});

  final SnoopExportHandler onExport;

  @override
  Widget build(BuildContext context) => LiveBuilder(
    listenable: Snoop.listenable,
    builder: (context) {
      final enabled = Snoop.hasRecords || Snoop.state.count > 0;
      return PopupMenuButton<_ExportKind>(
        key: const ValueKey<String>('snoop.more'),
        tooltip: 'More',
        enabled: enabled,
        color: InspectorColors.card,
        iconSize: 19,
        iconColor: Colors.white70,
        style: IconButton.styleFrom(
          visualDensity: VisualDensity.compact,
          disabledForegroundColor: Colors.white24,
        ),
        icon: const Icon(Icons.more_vert),
        onSelected: (kind) => onExport(switch (kind) {
          _ExportKind.har => harExport(),
          _ExportKind.session => sessionExport(),
        }),
        itemBuilder: (context) => <PopupMenuEntry<_ExportKind>>[
          _item(
            _ExportKind.har,
            'Export network calls (HAR)',
            'Opens in Chrome DevTools, Charles, Proxyman',
            enabled: !Snoop.network.isEmpty,
          ),
          _item(_ExportKind.session, 'Export full session (JSON)', 'Calls, state, logs and routes'),
          const PopupMenuItem<_ExportKind>(
            enabled: false,
            height: 28,
            child: Text(
              'snoop $snoopVersion',
              style: TextStyle(color: Colors.white24, fontSize: 10),
            ),
          ),
        ],
      );
    },
  );

  static PopupMenuItem<_ExportKind> _item(
    _ExportKind kind,
    String title,
    String subtitle, {
    bool enabled = true,
  }) => PopupMenuItem<_ExportKind>(
    value: kind,
    enabled: enabled,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(title, style: TextStyle(color: enabled ? Colors.white : Colors.white38, fontSize: 13)),
        Text(subtitle, style: const TextStyle(color: Colors.white38, fontSize: 11)),
      ],
    ),
  );
}

/// Turns the floating bubble on or off.
class _BubbleSwitch extends StatelessWidget {
  const _BubbleSwitch();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: Snoop.bubble,
    builder: (context, isOn, _) => Tooltip(
      message: isOn ? 'Hide floating bubble' : 'Show floating bubble',
      child: SizedBox(
        height: 28,
        child: FittedBox(
          child: Switch(
            key: const ValueKey<String>('snoop.bubble_switch'),
            value: isOn,
            activeThumbColor: Colors.white,
            activeTrackColor: InspectorColors.accentOf(context),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: (value) => Snoop.bubble.value = value,
          ),
        ),
      ),
    ),
  );
}
