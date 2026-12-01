import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

const size = 28; // model input size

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

void main() => runApp(const DermApp());

class DermApp extends StatelessWidget {
  const DermApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'DermScan',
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

class ScanPage extends StatefulWidget {
  final Future<void> Function(String, double) onResult;
  const ScanPage({super.key, required this.onResult});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  Interpreter? _interp;
  File? _file;
  List<double>? _probs;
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
    final x = await ImagePicker().pickImage(source: s);
    if (x == null || _interp == null) return;
    setState(() {
      _file = File(x.path);
      _probs = null;
      _error = null;
      _busy = true;
    });
    try {
      var image = img.decodeImage(await File(x.path).readAsBytes())!;
      image = img.bakeOrientation(image);
      final r = img.copyResize(image,
          width: size, height: size, interpolation: img.Interpolation.linear);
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
            '• Keep the lesion in the centre and in focus\n'
            '• Do not use filters or edit the photo\n'
            '• One lesion per photo'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))
        ],
      ),
    );
  }

  Widget _result(List<double> p, int best) {
    final label = classes[best];
    final conf = p[best];
    final color = sevColor(severity[label]!);
    final order = List.generate(p.length, (i) => i)..sort((a, b) => p[b].compareTo(p[a]));
    return Card(
      color: color.withValues(alpha: 0.12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(label,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: color))),
            Chip(label: Text('${(conf * 100).toStringAsFixed(1)}%')),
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
              Expanded(
                  child: Text('Low confidence: this result is unreliable. Retake the photo.')),
            ]),
          ],
          const Divider(height: 24),
          const Text('All probabilities', style: TextStyle(fontWeight: FontWeight.bold)),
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
        const Text('DermScan', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
        const Text('AI skin lesion classifier (educational)', style: TextStyle(color: Colors.grey)),
        const SizedBox(height: 16),
        Container(
          height: 240,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
              color: Colors.blueGrey.shade50, borderRadius: BorderRadius.circular(16)),
          child: _file == null
              ? const Center(child: Text('No image selected', style: TextStyle(color: Colors.grey)))
              : Image.file(_file!, fit: BoxFit.cover, width: double.infinity),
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
                        '${conf.toStringAsFixed(1)}%  •  ${t.day}/${t.month}/${t.year} '
                        '${t.hour}:${t.minute.toString().padLeft(2, '0')}'),
                  );
                },
              ),
      ),
    ]);
  }
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});
  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: const [
      Text('About', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
      SizedBox(height: 12),
      Text('Skin Disease Detection System using CNN\nDeep Learning course project',
          style: TextStyle(fontSize: 16)),
      SizedBox(height: 12),
      Text('Team: Farah Khatoon, Muskan, Shivani'),
      SizedBox(height: 16),
      Text('How it works', style: TextStyle(fontWeight: FontWeight.bold)),
      Text('Your photo is resized to 28x28 pixels and passed to a CNN that runs fully '
          'on this phone using TensorFlow Lite. Nothing is uploaded anywhere.'),
      SizedBox(height: 16),
      Text('Model', style: TextStyle(fontWeight: FontWeight.bold)),
      // EDIT THIS LINE after you train your own model:
      Text('Open-source pretrained CNN (28x28 input, 8 classes), converted to TensorFlow Lite.'),
      SizedBox(height: 16),
      Text('Limitations', style: TextStyle(fontWeight: FontWeight.bold)),
      Text('The model is small and was trained on dermoscopy images, so accuracy on ordinary '
          'phone photos is limited and results can be wrong. This app is for education only '
          'and is not a medical diagnosis. Please consult a dermatologist.'),
    ]);
  }
}