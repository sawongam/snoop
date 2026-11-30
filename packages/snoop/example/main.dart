import 'package:flutter/material.dart';
import 'package:snoop/snoop.dart';

/// Feature flags shown in a custom tab.
final flags = ValueNotifier<Map<String, bool>>(<String, bool>{
  'new_checkout': true,
  'dark_mode': false,
});

void main() {
  runApp(
    MaterialApp(
      // Mount the overlay once. Add adapters (snoop_dio, snoop_bloc, ...) to
      // fill the Network and State tabs.
      builder: (context, child) => SnoopOverlay(
        tabs: <SnoopTab>[
          ...SnoopTab.defaults,
          SnoopTab(
            id: 'flags',
            label: 'Flags',
            searchHint: 'Flag name',
            listenable: flags,
            builder: (context, query) => const _FlagsView(),
          ),
        ],
        child: child!,
      ),
      navigatorObservers: <NavigatorObserver>[SnoopRouteObserver()],
      home: const _HomePage(),
    ),
  );
}

class _HomePage extends StatelessWidget {
  const _HomePage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Snoop')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: <Widget>[
            ElevatedButton(
              onPressed: () => Snoop.logs.log('Hello from the example', source: 'Home'),
              child: const Text('Log a line'),
            ),
            ElevatedButton(
              onPressed: () => Snoop.logs.log(
                'Something went wrong',
                level: SnoopLogLevel.error,
                source: 'Home',
                error: StateError('demo'),
                stackTrace: StackTrace.current,
              ),
              child: const Text('Log an error'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  settings: const RouteSettings(name: '/details'),
                  builder: (_) => Scaffold(appBar: AppBar(title: const Text('Details'))),
                ),
              ),
              child: const Text('Push a route'),
            ),
            ElevatedButton(
              onPressed: () => SnoopOverlay.open(context, tab: 'flags'),
              child: const Text('Open the Flags tab'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FlagsView extends StatelessWidget {
  const _FlagsView();

  @override
  Widget build(BuildContext context) {
    final entries = flags.value.entries.toList();
    return ListView(
      children: <Widget>[
        for (final flag in entries)
          SwitchListTile(
            title: Text(flag.key),
            value: flag.value,
            onChanged: (on) => flags.value = <String, bool>{...flags.value, flag.key: on},
          ),
      ],
    );
  }
}
