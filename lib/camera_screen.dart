import 'dart:typed_data';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  // 🔧 เปลี่ยน IP ให้ตรงกับ ESP32-CAM ของคุณ
  static const String camBaseUrl = 'http://172.20.10.2';

  Uint8List? _imageBytes;
  bool _loading = false;
  bool _flashOn = false;
  String? _error;

  bool _saving = false;

  Future<void> _takePhoto() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final url = Uri.parse(
      _flashOn ? '$camBaseUrl/jpg?flash=on' : '$camBaseUrl/jpg',
    );

    try {
      final res = await http.get(url).timeout(const Duration(seconds: 8));

      if (res.statusCode == 200) {
        setState(() {
          _imageBytes = res.bodyBytes;
        });
      } else {
        setState(() {
          _error = 'HTTP ${res.statusCode}';
        });
      }
    } catch (e) {
      setState(() {
        _error = e.toString();
      });
    }

    setState(() {
      _loading = false;
    });
  }

  Future<Directory> _photosDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'microgreen_photos'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> _saveToApp() async {
    if (_imageBytes == null) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final dir = await _photosDir();
      final ts = DateTime.now();
      final fileName =
          'mg_${ts.year.toString().padLeft(4, '0')}${ts.month.toString().padLeft(2, '0')}${ts.day.toString().padLeft(2, '0')}_'
          '${ts.hour.toString().padLeft(2, '0')}${ts.minute.toString().padLeft(2, '0')}${ts.second.toString().padLeft(2, '0')}.jpg';

      final file = File(p.join(dir.path, fileName));
      await file.writeAsBytes(_imageBytes!, flush: true);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Saved to App Album ✅'),
          duration: Duration(seconds: 2),
        ),
      );
    } catch (e) {
      setState(() {
        _error = 'Save failed: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  void _openAlbum() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const AppAlbumScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canSave = _imageBytes != null && !_loading && !_saving;

    return Scaffold(
      appBar: AppBar(
        title: const Text('ESP32-CAM'),
        actions: [
          IconButton(
            tooltip: 'Album',
            onPressed: _openAlbum,
            icon: const Icon(Icons.photo_library_outlined),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            // ---------- Preview ----------
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.black12,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: _imageBytes != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Image.memory(
                          _imageBytes!,
                          fit: BoxFit.contain,
                        ),
                      )
                    : const Center(
                        child: Text(
                          'No image',
                          style: TextStyle(color: Colors.black54),
                        ),
                      ),
              ),
            ),

            const SizedBox(height: 16),

            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Error: $_error',
                  style: const TextStyle(color: Colors.red),
                ),
              ),

            // ---------- Controls ----------
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    icon: _loading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.camera_alt),
                    label: const Text('Take Photo'),
                    onPressed: _loading ? null : _takePhoto,
                  ),
                ),
                const SizedBox(width: 12),
                IconButton(
                  tooltip: 'Flash',
                  icon: Icon(
                    _flashOn ? Icons.flash_on : Icons.flash_off,
                    color: _flashOn ? Colors.amber : Colors.grey,
                  ),
                  onPressed: () {
                    setState(() {
                      _flashOn = !_flashOn;
                    });
                  },
                ),
              ],
            ),

            const SizedBox(height: 10),

            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    icon: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_alt),
                    label: const Text('Save to App'),
                    onPressed: canSave ? _saveToApp : null,
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Album'),
                  onPressed: _openAlbum,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class AppAlbumScreen extends StatefulWidget {
  const AppAlbumScreen({super.key});

  @override
  State<AppAlbumScreen> createState() => _AppAlbumScreenState();
}

class _AppAlbumScreenState extends State<AppAlbumScreen> {
  bool _loading = true;
  String? _error;
  List<FileSystemEntity> _files = [];

  Future<Directory> _photosDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'microgreen_photos'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final dir = await _photosDir();
      final items = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.toLowerCase().endsWith('.jpg'))
          .toList();

      // sort newest first
      items.sort((a, b) {
        final am = a.lastModifiedSync();
        final bm = b.lastModifiedSync();
        return bm.compareTo(am);
      });

      setState(() {
        _files = items;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
      });
    } finally {
      setState(() {
        _loading = false;
      });
    }
  }

  Future<void> _deleteFile(File f) async {
    try {
      await f.delete();
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Deleted ✅')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Delete failed: $e')),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('App Album'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text('Error: $_error'))
              : _files.isEmpty
                  ? const Center(child: Text('No saved photos yet'))
                  : GridView.builder(
                      padding: const EdgeInsets.all(12),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                      ),
                      itemCount: _files.length,
                      itemBuilder: (context, i) {
                        final f = _files[i] as File;
                        return GestureDetector(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => PhotoViewerScreen(file: f),
                              ),
                            ).then((_) => _load());
                          },
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.file(
                              f,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                color: Colors.black12,
                                child: const Center(
                                  child: Icon(Icons.broken_image_outlined),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
    );
  }
}

class PhotoViewerScreen extends StatelessWidget {
  final File file;
  const PhotoViewerScreen({super.key, required this.file});

  @override
  Widget build(BuildContext context) {
    final fileName = p.basename(file.path);

    return Scaffold(
      appBar: AppBar(
        title: Text(fileName),
        actions: [
          IconButton(
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Delete this photo?'),
                  content: const Text('This will remove it from the app album.'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              );

              if (ok == true) {
                await file.delete();
                if (context.mounted) Navigator.pop(context);
              }
            },
          ),
        ],
      ),
      body: Center(
        child: InteractiveViewer(
          child: Image.file(file),
        ),
      ),
    );
  }
}
