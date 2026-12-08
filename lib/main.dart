import 'dart:io';

import 'dart:ui' show AppExitResponse;

import 'package:material_ui/material_ui.dart';

import 'local/crawl_cli.dart';
import 'ui/interactive_probe.dart';
import 'state/prefs.dart';
import 'state/session.dart';
import 'timing/ui_timing.dart';
import 'ui/input_modality.dart';
import 'ui/pointer_tooltip.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

/// Where the first command-line argument points: an existing directory (open it with the local
/// backend, no Neovim), else an address to connect to (the Neovim backend). Without an argument, [envAddress] (`NVIMOS_ADDR`).
/// [isDir] replaces the file-system check (tests).
({String? dir, String? address}) launchTarget(
  List<String> args, {
  String? envAddress,
  bool Function(String path)? isDir,
}) {
  final arg = args.isEmpty ? null : args.first;
  if (arg == null) return (dir: null, address: envAddress);
  if ((isDir ?? (p) => Directory(p).existsSync())(arg)) {
    return (dir: Directory(arg).absolute.path, address: null);
  }
  return (dir: null, address: arg);
}

/// The folder to open locally when the command line names nothing: the last folder opened with the
/// local backend that still exists, else [cwd]. Local mode is the default; Neovim only when an
/// address is given (argument or `NVIMOS_ADDR`) or picked on the connect screen.
String startupFolder(List<Recent> recents, String cwd, {bool Function(String path)? isDir}) {
  final exists = isDir ?? (p) => Directory(p).existsSync();
  for (final r in recents) {
    if (r.kind == BackendKind.local && exists(r.target)) return r.target;
  }
  return cwd;
}

/// A broken state file was kept aside, or left in place: say so once. The path is in the message,
/// because the notice bar dismisses itself and does not open Details.
void showPrefsRecovery(Session session) {
  final message = session.prefs.recoveryNotice;
  if (message == null) return;
  session.notices.show(message, failure: true);
}

/// A directory to open locally or the address of Neovim: the first command-line argument (an
/// existing directory there wins), else NVIMOS_ADDR; with neither, the [startupFolder] locally.
///
/// `--crawl` runs the Repos crawl without a window and exits (see [parseCrawlArgs]); the runner
/// attaches the console for it, and `make crawl` waits for it.
Future<void> main(List<String> args) async {
  CrawlArgs? crawl;
  try {
    crawl = parseCrawlArgs(args);
  } on FormatException catch (e) {
    stderr.writeln('${e.message}\n$crawlUsage');
    exit(2);
  }
  if (crawl != null) {
    // The reader of the output went away (`| head`, a closed pipe): stop at once and quietly, as a
    // command-line tool does. The error comes through `done`, not from the write.
    for (final sink in [stdout, stderr]) {
      sink.done.then<void>((_) {}, onError: (Object _) => exit(0));
    }
    final code = await runCrawl(crawl, stdout, stderr, saved: savedCrawlSettings());
    try {
      await stdout.flush();
      await stderr.flush();
    } on IOException {
      // no console to flush to
    }
    exit(code);
  }
  final stray = strayFlag(args);
  if (stray != null) {
    stderr.writeln('unknown flag $stray: the command line takes a folder, host:port or --crawl\n$crawlUsage');
    exit(2);
  }
  final target = launchTarget(args, envAddress: Platform.environment['NVIMOS_ADDR']);
  WidgetsFlutterBinding.ensureInitialized();
  UiTiming.instance.start();
  InputModality.instance.watch();
  runApp(NvimosApp(address: target.address, directory: target.dir));
}

class NvimosApp extends StatefulWidget {
  const NvimosApp({super.key, this.address, this.directory});

  final String? address;

  /// A directory named on the command line: it is opened with the local backend.
  final String? directory;

  @override
  State<NvimosApp> createState() => _NvimosAppState();
}

class _NvimosAppState extends State<NvimosApp> {
  final _session = Session(prefs: Prefs.load());
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onExitRequested: _onExit);
    showPrefsRecovery(_session);
    PointerTooltips.instance.install();
    InteractiveProbe.install(_session);
    _session.pointerSize
      ..addListener(_pointerSizeChanged)
      ..start();
    _pointerSizeChanged();
    final address = widget.address;
    if (address != null && widget.directory == null) {
      _session.connect(address: address);
    } else {
      final dir = widget.directory ?? startupFolder(_session.recents, Directory.current.path);
      _session.openFolder(dir, openProject: true);
    }
  }

  /// Closing the window: write this session's UI timings, then quit.
  Future<AppExitResponse> _onExit() async {
    await UiTiming.instance.save(closing: true);
    return AppExitResponse.exit;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _session.dispose();
    super.dispose();
  }

  /// Tooltips go by the pointer's size (Automatic or the Settings number); read when they show, so
  /// nothing rebuilds.
  void _pointerSizeChanged() => PointerTooltips.instance.pointerSize = _session.pointerSize.pointerLogicalPx;

  @override
  Widget build(BuildContext context) {
    return SessionScope(
      session: _session,
      child: MaterialApp(title: 'nvimos', debugShowCheckedModeBanner: false, theme: buildTheme(), home: const Shell()),
    );
  }
}
