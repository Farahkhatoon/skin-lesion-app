import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

// ================= EDIT THESE =================
const appName = 'SkinSense';
const appTagline = 'A friendly first look at your skin';
const appVersion = '1.1.0';
const contactEmail = 'farahkhatoon47@gmail.com';
const institution = 'Sukkur IBA University';
const team = <Map<String, String>>[
  {'name': 'Farah Khatoon', 'role': 'Partner', 'photo': 'assets/team/farah.jpg'},
  {'name': 'Muskan', 'role': 'Partner', 'photo': 'assets/team/muskan.jpg'},
];
// ==============================================

const size = 28;        // model input size
const minSkin = 0.35;   // minimum share of skin-coloured pixels (lower it if real skin is rejected)

const classes = [
  'Actinic keratoses', 'Basal cell carcinoma', 'Benign keratosis-like lesions',
  'Dermatofibroma', 'Healthy skin', 'Vascular lesions', 'Melanocytic nevi', 'Melanoma',
];

const desc = {
  'Actinic keratoses': 'Rough, scaly patches caused by sun damage. Pre-cancerous. Consult a dermatologist.',
  'Basal cell carcinoma': 'Most common type of skin cancer. Please consult a dermatologist for evaluation.',
  'Benign keratosis-like lesions': 'Usually harmless. Consult if concerned about appearance or growth.',
  'Dermatofibroma': 'Common benign skin growth, usually firm and slightly raised.',
  'Healthy skin': 'No visible lesion detected. Continue regular skin checks and sun protection.',
  'Vascular lesions': 'Usually benign. Consult if bleeding or rapidly changing.',
  'Melanocytic nevi': 'Commonly known as moles. Generally harmless; monitor for changes.',
  'Melanoma': 'A serious form of skin cancer. Please consult a dermatologist as soon as possible.',
};

const severity = {
  'Actinic keratoses': 'Medium',
  'Basal cell carcinoma': 'Medium-High',
  'Benign keratosis-like lesions': 'Low',
  'Dermatofibroma': 'Low',
  'Healthy skin': 'None',
  'Vascular lesions': 'Low',
  'Melanocytic nevi': 'Low',
  'Melanoma': 'High',
};

Color sevColor(String s) {
  switch (s) {
    case 'High':
      return Colors.red;
    case 'Medium-High':
      return Colors.deepOrange;
    case 'Medium':
      return Colors.orange;
    default:
      return Colors.green;
  }
}

/// Share of pixels whose colour falls in a typical skin range (YCbCr rule).
double skinRatio(img.Image im) {
  var skin = 0;
  for (var y = 0; y < im.height; y++) {
    for (var x = 0; x < im.width; x++) {
      final p = im.getPixel(x, y);
      final r = p.r.toDouble(), g = p.g.toDouble(), b = p.b.toDouble();
      final cb = 128 - 0.168736 * r - 0.331264 * g + 0.5 * b;
      final cr = 128 + 0.5 * r - 0.418688 * g - 0.081312 * b;
      if (cb >= 77 && cb <= 127 && cr >= 133 && cr <= 173) skin++;
    }
  }
  return skin / (im.width * im.height);
}

void main() => runApp(const SkinApp());

class SkinApp extends StatelessWidget {
  const SkinApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: appName,
        theme: ThemeData(colorSchemeSeed: const Color(0xFF1565C0), useMaterial3: true),
        home: const MainShell(),
      );
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _tab = 0;
  List<Map<String, dynamic>> _history = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getStringList('history') ?? [];
    setState(() => _history =
        raw.map((s) => jsonDecode(s) as Map<String, dynamic>).toList());
  }

  Future<void> _add(String label, double conf) async {
    _history.insert(0, {
      'label': label,
      'conf': conf,
      'time': DateTime.now().toIso8601String(),
    });
    final p = await SharedPreferences.getInstance();
    await p.setStringList('history', _history.map((e) => jsonEncode(e)).toList());
    setState(() {});
  }

  Future<void> _clear() async {
    final p = await SharedPreferences.getInstance();
    await p.remove('history');
    setState(() => _history = []);
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      ScanPage(onResult: _add),
      HistoryPage(items: _history, onClear: _clear),
      const AboutPage(),
    ];
    return Scaffold(
      body: SafeArea(child: IndexedStack(index: _tab, children: pages)),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.document_scanner_outlined), label: 'Scan'),
          NavigationDestination(icon: Icon(Icons.history), label: 'History'),
          NavigationDestination(icon: Icon(Icons.info_outline), label: 'About'),
        ],
      ),
    );
  }
}

// ---------------- Frame (crop) screen ----------------
class CropPage extends StatefulWidget {
  final File file;
  const CropPage({super.key, required this.file});
  @override
  State<CropPage> createState() => _CropPageState();
}

class _CropPageState extends State<CropPage> {
  final _key = GlobalKey();
  bool _busy = false;

  Future<void> _done() async {
    setState(() => _busy = true);
    final boundary = _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (!mounted) return;
    Navigator.pop(context, data!.buffer.asUint8List());
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width - 32;
    return Scaffold(
      appBar: AppBar(title: const Text('Frame the lesion')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            const Text(
                'Pinch to zoom and drag the photo until the lesion fills the square. '
                'Keep it sharp and well lit.',
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            SizedBox(
              width: w,
              height: w,
              child: Stack(children: [
                RepaintBoundary(
                  key: _key,
                  child: Container(
                    color: Colors.black,
                    width: w,
                    height: w,
                    child: ClipRect(
                      child: InteractiveViewer(
                        minScale: 1,
                        maxScale: 8,
                        boundaryMargin: const EdgeInsets.all(double.infinity),
                        child: Image.file(widget.file, fit: BoxFit.contain, width: w, height: w),
                      ),
                    ),
                  ),
                ),
                IgnorePointer(child: CustomPaint(size: Size(w, w), painter: _FramePainter())),
              ]),
            ),
            const Spacer(),
            Row(children: [
              Expanded(
                  child: OutlinedButton(
                      onPressed: () => Navigator.pop(context), child: const Text('Cancel'))),
              const SizedBox(width: 12),
              Expanded(
                  child: FilledButton(
                      onPressed: _busy ? null : _done,
                      child: _busy
                          ? const SizedBox(
                              height: 20, width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('Analyze'))),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final border = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4;
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(2, 2, s.width - 4, s.height - 4), const Radius.circular(12)),
        border);
    final guide = Paint()
      ..color = Colors.white70
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawCircle(Offset(s.width / 2, s.height / 2), s.width * 0.32, guide);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ---------------- Scan screen ----------------
class ScanPage extends StatefulWidget {
  final Future<void> Function(String, double) onResult;
  const ScanPage({super.key, required this.onResult});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  Interpreter? _interp;
  Uint8List? _crop;
  List<double>? _probs;
  bool _noSkin = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    Interpreter.fromAsset('assets/skin_model.tflite')
        .then((i) => setState(() => _interp = i))
        .catchError((e) => setState(() => _error = 'Model load failed: $e'));
  }

  Future<void> _pick(ImageSource s) async {
    if (_interp == null) return;
    final x = await ImagePicker().pickImage(source: s, maxWidth: 1600, imageQuality: 90);
    if (x == null || !mounted) return;
    final bytes = await Navigator.of(context).push<Uint8List>(
        MaterialPageRoute(builder: (_) => CropPage(file: File(x.path))));
    if (bytes == null || !mounted) return;
    setState(() {
      _crop = bytes;
      _probs = null;
      _noSkin = false;
      _error = null;
      _busy = true;
    });
    try {
      final decoded = img.decodeImage(bytes)!;
      final r = img.copyResize(decoded,
          width: size, height: size, interpolation: img.Interpolation.linear);
      if (skinRatio(r) < minSkin) {
        setState(() {
          _noSkin = true;
          _busy = false;
        });
        return;
      }
      final input = [
        List.generate(size, (y) => List.generate(size, (xx) {
              final p = r.getPixel(xx, y);
              return [p.r / 255.0, p.g / 255.0, p.b / 255.0];
            }))
      ];
      final output = [List.filled(classes.length, 0.0)];
      _interp!.run(input, output);
      final probs = output[0];
      var best = 0;
      for (var i = 1; i < probs.length; i++) {
        if (probs[i] > probs[best]) best = i;
      }
      setState(() => _probs = probs);
      await widget.onResult(classes[best], probs[best]);
    } catch (e) {
      setState(() => _error = 'Prediction failed: $e');
    }
    setState(() => _busy = false);
  }

  void _showTips() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Tips for a good photo'),
        content: const Text(
            '• Use bright, even light (avoid flash glare)\n'
            '• Hold the camera steady, 10-15 cm away\n'
            '• Zoom the frame so the lesion fills the square\n'
            '• Photograph bare skin only, no clothes or background\n'
            '• Do not use filters or edit the photo\n'
            '• One lesion per photo'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))
        ],
      ),
    );
  }

  Widget _noSkinCard() {
    return Card(
      elevation: 0,
      color: Colors.orange.withValues(alpha: 0.12),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Colors.orange.withValues(alpha: 0.5))),
      child: const Padding(
        padding: EdgeInsets.all(16),
        child: Row(children: [
          Icon(Icons.search_off, color: Colors.orange, size: 32),
          SizedBox(width: 12),
          Expanded(
              child: Text(
                  'No skin detected in the frame.\nMove closer, fill the square with the '
                  'skin lesion, and try again.')),
        ]),
      ),
    );
  }

  Widget _result(List<double> p, int best) {
    final label = classes[best];
    final conf = p[best];
    final color = sevColor(severity[label]!);
    final order = List.generate(p.length, (i) => i)..sort((a, b) => p[b].compareTo(p[a]));
    return Card(
      elevation: 0,
      color: Color.alphaBlend(color.withValues(alpha: 0.10), Colors.white),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: color.withValues(alpha: 0.4))),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(label,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: color))),
            Chip(label: Text('Score ${(conf * 100).toStringAsFixed(1)}%')),
          ]),
          Text('Risk level: ${severity[label]}',
              style: TextStyle(color: color, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text(desc[label]!),
          if (conf < 0.6) ...[
            const SizedBox(height: 8),
            const Row(children: [
              Icon(Icons.warning_amber, color: Colors.orange),
              SizedBox(width: 8),
              Expanded(child: Text('Low score: this result is unreliable. Retake the photo.')),
            ]),
          ],
          const SizedBox(height: 8),
          const Text(
              'The score shows how sure the model is, not whether it is correct. '
              'Even a very high score can be wrong.',
              style: TextStyle(color: Colors.grey, fontSize: 12)),
          const Divider(height: 24),
          const Text('All scores', style: TextStyle(fontWeight: FontWeight.bold)),
          for (final i in order) ...[
            const SizedBox(height: 6),
            Text('${classes[i]}  ${(p[i] * 100).toStringAsFixed(1)}%',
                style: const TextStyle(fontSize: 12)),
            LinearProgressIndicator(
                value: p[i], minHeight: 6, borderRadius: BorderRadius.circular(4)),
          ],
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _probs;
    var best = 0;
    if (p != null) {
      for (var i = 1; i < p.length; i++) {
        if (p[i] > p[best]) best = i;
      }
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(appName, style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
        const Text(appTagline, style: TextStyle(color: Colors.grey)),
        const SizedBox(height: 16),
        Center(
          child: Container(
            width: 240,
            height: 240,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
                color: Colors.blueGrey.shade50, borderRadius: BorderRadius.circular(16)),
            child: _crop == null
                ? const Center(
                    child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('Take or choose a photo, then fit the lesion inside the frame',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey))))
                : Image.memory(_crop!, fit: BoxFit.cover),
          ),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: FilledButton.icon(
                  onPressed: () => _pick(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt),
                  label: const Text('Camera'))),
          const SizedBox(width: 12),
          Expanded(
              child: OutlinedButton.icon(
                  onPressed: () => _pick(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library),
                  label: const Text('Gallery'))),
        ]),
        TextButton.icon(
            onPressed: _showTips,
            icon: const Icon(Icons.lightbulb_outline),
            label: const Text('Tips for a good photo')),
        if (_busy) const Center(child: CircularProgressIndicator()),
        if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
        if (_noSkin) _noSkinCard(),
        if (p != null) _result(p, best),
        const SizedBox(height: 16),
        const Text(
            'For educational use only. Not a medical diagnosis. Please consult a qualified dermatologist.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey, fontSize: 12)),
      ],
    );
  }
}

// ---------------- History screen ----------------
class HistoryPage extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  final VoidCallback onClear;
  const HistoryPage({super.key, required this.items, required this.onClear});

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          const Expanded(
              child: Text('Scan history',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold))),
          if (items.isNotEmpty) TextButton(onPressed: onClear, child: const Text('Clear')),
        ]),
      ),
      Expanded(
        child: items.isEmpty
            ? const Center(child: Text('No scans yet'))
            : ListView.builder(
                itemCount: items.length,
                itemBuilder: (_, i) {
                  final it = items[i];
                  final label = it['label'] as String;
                  final t = DateTime.parse(it['time'] as String);
                  final conf = (it['conf'] as num) * 100;
                  return ListTile(
                    leading: CircleAvatar(
                        backgroundColor: sevColor(severity[label] ?? 'Low'),
                        child: const Icon(Icons.healing, color: Colors.white)),
                    title: Text(label),
                    subtitle: Text(
                        'Score ${conf.toStringAsFixed(1)}%  •  ${t.day}/${t.month}/${t.year} '
                        '${t.hour}:${t.minute.toString().padLeft(2, '0')}'),
                  );
                },
              ),
      ),
    ]);
  }
}

// ---------------- About screen ----------------
class TeamTile extends StatelessWidget {
  final String name, role, photo;
  const TeamTile({super.key, required this.name, required this.role, required this.photo});
  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: ClipOval(
        child: Image.asset(photo,
            width: 56,
            height: 56,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stack) => CircleAvatar(
                radius: 28, child: Text(name[0], style: const TextStyle(fontSize: 22)))),
      ),
      title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(role),
    );
  }
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  Widget _section(String title, Widget child) => Padding(
        padding: const EdgeInsets.only(top: 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          child,
        ]),
      );

  Widget _step(IconData icon, String title, String text) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: CircleAvatar(
            backgroundColor: const Color(0xFFE3F2FD),
            child: Icon(icon, color: const Color(0xFF1565C0))),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(text),
      );

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(20), children: [
      Center(
        child: Container(
          width: 88,
          height: 88,
          decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: [Color(0xFF1565C0), Color(0xFF0D3782)])),
          child: const Icon(Icons.health_and_safety, color: Colors.white, size: 48),
        ),
      ),
      const SizedBox(height: 12),
      const Center(
          child: Text(appName, style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold))),
      const Center(child: Text(appTagline, style: TextStyle(color: Colors.grey))),
      const Center(child: Text('Version $appVersion', style: TextStyle(color: Colors.grey))),
      _section(
          'Our mission',
          const Text(
              '$appName gives people a quick, educational first look at a skin lesion. '
              'Frame a photo of the lesion and the app shows which of 8 skin categories it '
              'most resembles, with simple information about each one.')),
      _section(
          'How it works',
          Column(children: [
            _step(Icons.crop_free, 'Frame it',
                'Take or choose a photo and fit the lesion inside the frame.'),
            _step(Icons.memory, 'Analyze on your phone',
                'A compact neural network (TensorFlow Lite) runs entirely on your device.'),
            _step(Icons.fact_check, 'Read the result',
                'See the closest category, a risk note and simple advice.'),
          ])),
      _section(
          'Our team',
          Column(children: [
            for (final m in team)
              TeamTile(name: m['name']!, role: m['role']!, photo: m['photo']!),
            const Align(
                alignment: Alignment.centerLeft,
                child: Text('Developed at $institution',
                    style: TextStyle(color: Colors.grey))),
          ])),
      _section(
          'Contact us',
          Card(
            elevation: 0,
            color: const Color(0xFFF1F6FC),
            child: ListTile(
              leading: const Icon(Icons.email_outlined),
              title: const Text(contactEmail),
              subtitle: const Text('Questions, feedback or collaboration? Tap to copy our email.'),
              onTap: () {
                Clipboard.setData(const ClipboardData(text: contactEmail));
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Email address copied')));
              },
            ),
          )),
      _section(
          'Privacy',
          const Text(
              'Your photos are analysed on your phone and are never uploaded. The app only '
              'saves the result (category, score, time) in your History, and you can clear it '
              'at any time.')),
      _section(
          'Model and limitations',
          const Text(
              'The model is a small CNN with 28x28 input and 8 classes, converted to '
              'TensorFlow Lite. It was trained on dermoscopy images, so results on ordinary '
              'phone photos can be wrong, and a high score is not proof of a diagnosis.')),
      _section(
          'Acknowledgements',
          const Text(
              'Base model: open-source DermScan-AI project by hyk4ll, converted to TensorFlow '
              'Lite and integrated into this app by our team. Dataset: HAM10000 / ISIC.')),
      const SizedBox(height: 22),
      Card(
        elevation: 0,
        color: Colors.red.withValues(alpha: 0.08),
        child: const Padding(
          padding: EdgeInsets.all(14),
          child: Text(
              'Medical disclaimer: $appName is for education only. It is not a medical device '
              'and does not diagnose, treat or replace a doctor. If you notice a new or '
              'changing skin lesion, please see a qualified dermatologist.'),
        ),
      ),
      const SizedBox(height: 16),
      Center(
          child: Text('© ${DateTime.now().year} $appName',
              style: const TextStyle(color: Colors.grey))),
    ]);
  }
}