import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

// Real phone on same Wi-Fi: your PC IP. Emulator: 'http://10.0.2.2:5000/predict'
const apiUrl = 'http://127.0.0.1:5000/predict';

void main() => runApp(const MaterialApp(
    debugShowCheckedModeBanner: false, home: Home()));

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  File? _img;
  Map<String, dynamic>? _res;
  String? _error;
  bool _busy = false;

  Future<void> _pick(ImageSource s) async {
    final x = await ImagePicker().pickImage(source: s);
    if (x == null) return;
    setState(() { _img = File(x.path); _res = null; _error = null; _busy = true; });
    try {
      final req = http.MultipartRequest('POST', Uri.parse(apiUrl))
        ..files.add(await http.MultipartFile.fromPath('image', x.path));
      final r = await http.Response.fromStream(
          await req.send().timeout(const Duration(seconds: 30)));
      setState(() => _res = jsonDecode(r.body));
    } catch (e) {
      setState(() => _error = 'Could not reach server: $e');
    }
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('DermScan - Skin Lesion Classifier')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          if (_img != null) Image.file(_img!, height: 220),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            ElevatedButton.icon(
                onPressed: () => _pick(ImageSource.gallery),
                icon: const Icon(Icons.photo), label: const Text('Gallery')),
                if (Platform.isAndroid || Platform.isIOS)
                  ElevatedButton.icon(
                    onPressed: () => _pick(ImageSource.camera),
                    icon: const Icon(Icons.camera_alt), label: const Text('Camera')),
          ]),
          const SizedBox(height: 20),
          if (_busy) const CircularProgressIndicator(),
          if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
          if (_res != null) ...[
            Text('${_res!['label']}',
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            Text('Confidence: ${(_res!['confidence'] * 100).toStringAsFixed(1)}%',
                style: const TextStyle(fontSize: 18)),
            const SizedBox(height: 8),
            Text('${_res!['description']}', textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text('${_res!['recommendation']}', textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
          const SizedBox(height: 24),
          const Text(
              'For educational use only. Not a medical diagnosis. Please consult a qualified dermatologist.',
              textAlign: TextAlign.center, style: TextStyle(color: Colors.grey)),
        ]),
      ),
    );
  }
}