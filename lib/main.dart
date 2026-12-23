import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'portal_links.dart';

const _brand = Color(0xFF1F3A8A);
const _gold = Color(0xFFFBBF24);
const _canvas = Color(0xFFF8FAFC);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: _brand,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ),
  );
  runApp(const AskPortalApp());
}

class AskPortalApp extends StatelessWidget {
  const AskPortalApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ASK Portal',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: _brand,
        primary: _brand,
        secondary: _gold,
        surface: _canvas,
      ),
      scaffoldBackgroundColor: _canvas,
    ),
    home: const PortalScreen(),
  );
}

class PortalScreen extends StatefulWidget {
  const PortalScreen({super.key});

  @override
  State<PortalScreen> createState() => _PortalScreenState();
}

class _PortalScreenState extends State<PortalScreen> {
  final _controller = WebViewController();
  final _bodyKey = GlobalKey();
  late final Future<String> _bridge;
  bool _ready = false;
  bool _loading = true;
  bool _failed = false;
  bool _busy = false;
  int _progress = 0;

  @override
  void initState() {
    super.initState();
    _bridge = rootBundle.loadString('assets/portal_bridge.js');
    unawaited(_configure());
  }

  Future<void> _configure() async {
    try {
      await _controller.setBackgroundColor(_canvas);
      await _controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await _controller.addJavaScriptChannel(
        'AskPortalMobile',
        onMessageReceived: (m) => unawaited(_handleMessage(m)),
      );
      await _controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.prevent;
            if (isPortalPage(uri) || isInlineResource(uri)) {
              return NavigationDecision.navigate;
            }
            if (!request.isMainFrame && uri.scheme == 'https') {
              return NavigationDecision.navigate;
            }
            if (canOpenExternally(uri)) unawaited(_openExternally(uri));
            return NavigationDecision.prevent;
          },
          onPageStarted: (_) {
            if (mounted) setState(() => _loading = true);
          },
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onPageFinished: (url) => unawaited(_finishPage(url)),
          onWebResourceError: (error) {
            if (error.isForMainFrame == true) _showLoadError();
          },
          onSslAuthError: (error) => error.cancel(),
        ),
      );
      final platform = _controller.platform;
      if (platform is AndroidWebViewController) {
        await platform.setMediaPlaybackRequiresUserGesture(true);
        await platform.setOnShowFileSelector(_pickFiles);
      }
      if (!mounted) return;
      setState(() => _ready = true);
      await _load(portalHome);
    } on PlatformException {
      _showLoadError();
    }
  }

  Future<List<String>> _pickFiles(FileSelectorParams params) async {
    try {
      final exts = <String>{};
      for (final t in params.acceptTypes) {
        for (final part in t.split(',')) {
          final v = part.trim().toLowerCase();
          if (v.startsWith('.')) exts.add(v.substring(1));
        }
      }
      final type = exts.isEmpty ? FileType.any : FileType.custom;
      final allowed = exts.isEmpty ? null : exts.toList();
      if (params.mode == FileSelectorMode.openMultiple) {
        final files = await FilePicker.pickFiles(
          type: type,
          allowedExtensions: allowed,
        );
        return files.map((f) => f.uri.toString()).toList();
      }
      final file = await FilePicker.pickFile(
        type: type,
        allowedExtensions: allowed,
      );
      return file == null ? <String>[] : [file.uri.toString()];
    } on PlatformException {
      _notify('Could not open the file picker.');
      return <String>[];
    }
  }

  Future<void> _load(Uri uri) async {
    setState(() {
      _failed = false;
      _loading = true;
    });
    try {
      await _controller.loadRequest(uri);
    } on PlatformException {
      _showLoadError();
    }
  }

  Future<void> _finishPage(String value) async {
    final uri = Uri.tryParse(value);
    if (!mounted || _failed || uri == null || !isPortalPage(uri)) return;
    try {
      await _controller.runJavaScript(await _bridge);
    } on PlatformException {
      // The page still works without the bridge.
    }
    if (mounted && !_failed) setState(() => _loading = false);
  }

  void _showLoadError() {
    if (!mounted) return;
    setState(() {
      _failed = true;
      _loading = false;
    });
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openExternally(Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on PlatformException {
      // No app on the device can handle this link.
    }
    _notify('This link could not be opened on your device.');
  }

  Future<void> _handleMessage(JavaScriptMessage message) async {
    try {
      final current = Uri.tryParse(await _controller.currentUrl() ?? '');
      if (!mounted || current == null || !isPortalPage(current)) return;
      switch (jsonDecode(message.message)) {
        case {'kind': 'open', 'url': final String url}:
          final uri = Uri.tryParse(url);
          if (uri != null && canOpenExternally(uri)) await _openExternally(uri);
        case {
          'kind': 'download',
          'filename': final String name,
          'mime': final String mime,
          'data': final String data,
        }:
          await _download(name, mime, base64Decode(data));
        case {
          'kind': 'print',
          'html': final String html,
          'title': final String title,
        }:
          await _print(html, title);
        case {'kind': 'error', 'message': final String text}:
          _notify(text);
      }
    } on FormatException {
      // Ignore malformed messages.
    } on PlatformException {
      _notify('That action could not be completed. Please try again.');
    }
  }

  String _safeName(String name) {
    final cleaned = name
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_')
        .trim();
    return cleaned.isEmpty ? 'download' : cleaned;
  }

  Future<void> _download(String name, String mime, Uint8List bytes) async {
    if (_busy) return;
    _busy = true;
    try {
      final dir = await getTemporaryDirectory();
      final folder = Directory('${dir.path}/downloads');
      if (!folder.existsSync()) folder.createSync(recursive: true);
      final file = File('${folder.path}/${_safeName(name)}');
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      final action = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  _safeName(name),
                  style: Theme.of(context).textTheme.titleMedium,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.open_in_new),
                title: const Text('Open'),
                onTap: () => Navigator.pop(context, 'open'),
              ),
              ListTile(
                leading: const Icon(Icons.share),
                title: const Text('Share / Save to Files'),
                onTap: () => Navigator.pop(context, 'share'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
      if (action == 'open') {
        final r = await OpenFilex.open(file.path, type: mime);
        if (r.type != ResultType.done) await _share(file, mime, name);
      } else if (action == 'share') {
        await _share(file, mime, name);
      }
    } catch (_) {
      _notify('The file could not be saved.');
    } finally {
      _busy = false;
    }
  }

  Future<void> _share(File file, String mime, String name) async {
    final box = _bodyKey.currentContext?.findRenderObject();
    final origin = box is RenderBox && box.hasSize
        ? box.localToGlobal(box.size.center(Offset.zero)) & const Size(1, 1)
        : null;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: mime)],
        fileNameOverrides: [_safeName(name)],
        sharePositionOrigin: origin,
      ),
    );
  }

  Future<void> _print(String html, String title) async {
    if (_busy) return;
    _busy = true;
    try {
      await Printing.layoutPdf(
        name: title,
        // convertHtml renders the portal's own print layout with the device's WebView.
        // ignore: deprecated_member_use
        onLayout: (format) => Printing.convertHtml(
          html: html,
          baseUrl: portalHome.origin,
          format: format,
        ),
      );
    } catch (_) {
      _notify('Printing is not available on this device.');
    } finally {
      _busy = false;
    }
  }

  Future<void> _onBack() async {
    if (await _controller.canGoBack()) {
      await _controller.goBack();
      return;
    }
    if (!mounted) return;
    final exit = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Exit ASK Portal?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Exit'),
          ),
        ],
      ),
    );
    if (exit == true) await SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_onBack());
    },
    child: Scaffold(
      backgroundColor: _brand,
      body: SafeArea(
        bottom: false,
        child: ColoredBox(
          color: _canvas,
          child: Stack(
            key: _bodyKey,
            fit: StackFit.expand,
            children: [
              if (_ready) WebViewWidget(controller: _controller),
              if (_loading && !_failed && _progress < 100)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: LinearProgressIndicator(
                    value: _progress == 0 ? null : _progress / 100,
                    minHeight: 3,
                    color: _gold,
                    backgroundColor: Colors.transparent,
                  ),
                ),
              if (!_ready || (_loading && _progress < 30 && !_failed))
                const _Splash(),
              if (_failed)
                _Offline(
                  onRetry: () => _ready
                      ? unawaited(_load(portalHome))
                      : unawaited(_configure()),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: _canvas,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset('assets/logo.png', width: 96, height: 96),
          const SizedBox(height: 16),
          Text(
            'ASK Portal',
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800, color: _brand),
          ),
          const SizedBox(height: 4),
          Text(
            'ASK International Consultancy',
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: Colors.black54),
          ),
          const SizedBox(height: 28),
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 3, color: _brand),
          ),
        ],
      ),
    ),
  );
}

class _Offline extends StatelessWidget {
  const _Offline({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: _canvas,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off_rounded, size: 56, color: _brand),
            const SizedBox(height: 16),
            Text(
              'No connection',
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'ASK Portal needs the internet. Check your connection and try again.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    ),
  );
}
