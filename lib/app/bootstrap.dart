import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../core/persistence/database.dart';

import '../features/tasks/task_repository.dart';
import '../features/trackers/tracker_repository.dart';
import 'obsidian.dart';
import 'platform_identity.dart';
import 'odin_blink.dart';
import 'layout.dart';
import 'shell.dart';

Future<void> launchOdin(Environment environment) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows) {
    await const MethodChannel('odin/window')
        .invokeMethod<void>('configurePlacement', {
          'profile': environment.name,
          'clientWidth': OdinLayout.desktopClientWidth.round(),
          'windowHeight': 900,
        });
  }
  runApp(Bootstrap(environment));
}

class Bootstrap extends StatefulWidget {
  const Bootstrap(this.environment, {super.key});
  final Environment environment;
  @override
  State<Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<Bootstrap> with WidgetsBindingObserver {
  late final environment = appFlavor == null
      ? widget.environment
      : Environment.values.byName(appFlavor!);
  late final db = OdinDatabase.open(environment);
  late Future<Map<String, int>> loading;

  PictureInfo? _launchLogo;
  bool _workspaceReady = false;

  Future<Map<String, int>> _load() async {
    final (preferences, svg) = await (db.preferences(), OrbitLogo.loaded).wait;
    final appearance = OdinAppearance.fromPreferences(preferences);
    unawaited(updatePlatformIdentity(appearance, environment));
    final reduced =
        preferences['reduced_motion'] == 1 ||
        WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .disableAnimations;
    if (!reduced) {
      final logo = await vg.loadPicture(
        SvgStringLoader(
          OrbitLogo.tinted(svg, appearance.accent, appearance.palette),
        ),
        null,
      );
      if (mounted) {
        _launchLogo = logo;
      } else {
        logo.picture.dispose();
      }
    }
    return preferences;
  }

  late final tasks = TaskRepository(db);
  late final trackers = TrackerRepository(
    db,
    deviceTick: Platform.isAndroid ? _androidStopwatchTick : null,
  );

  Future<({String id, int milliseconds})?> _androidStopwatchTick() async {
    try {
      final tick = await const MethodChannel('odin/stopwatch')
          .invokeListMethod<int>('read');
      return tick == null
          ? null
          : (id: 'android:${tick[0]}', milliseconds: tick[1]);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  DateTime today = DateTime.now();
  Timer? dayClock;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.deferFirstFrame();
    loading = _load().whenComplete(() {
      // Let FutureBuilder render the loaded appearance before revealing the view.
      binding.addPostFrameCallback((_) => binding.allowFirstFrame());
      binding.scheduleFrame();
    });
    binding.addObserver(this);
    dayClock = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _refreshClock(),
    );
  }

  void _refreshClock() {
    final current = DateTime.now();
    if (current.year != today.year ||
        current.month != today.month ||
        current.day != today.day ||
        current.hour != today.hour ||
        current.minute != today.minute) {
      setState(() => today = current);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshClock();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    dayClock?.cancel();
    _launchLogo?.picture.dispose();
    db.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, int>>(
    future: loading,
    builder: (context, result) {
      if (result.data case final preferences?) {
        final appearance = OdinAppearance.fromPreferences(preferences);
        return Stack(
          textDirection: TextDirection.ltr,
          fit: StackFit.expand,
          children: [
            OdinApp(
              environment: environment,
              today: today,
              tasks: tasks,
              trackers: trackers,
              preferences: preferences,
              save: db.save,
              onReady: _launchLogo == null || _workspaceReady
                  ? null
                  : () => setState(() => _workspaceReady = true),
            ),
            if (_launchLogo case final logo?)
              OdinBlink(
                logo: logo,
                ready: _workspaceReady,
                appearance: appearance,
              ),
          ],
        );
      }
      if (!result.hasError) {
        return ColoredBox(color: OdinPalette.dark.background);
      }
      return MaterialApp(
        scrollBehavior: const OdinScrollBehavior(),
        debugShowCheckedModeBanner: false,
        theme: obsidian(Color(accents['Emerald']!), false),
        home: Scaffold(
          backgroundColor: OdinPalette.dark.background,
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Local storage could not be opened.'),
                TextButton(
                  onPressed: () => setState(() => loading = _load()),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
