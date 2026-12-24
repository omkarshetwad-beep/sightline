
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const MaterialApp(debugShowCheckedModeBanner: false, home: Cam()));
}

class Cam extends StatefulWidget {
  const Cam({super.key});
  @override
  State<Cam> createState() => _CamState();
}

class _CamState extends State<Cam> {
  CameraController? c;
  double zoom = 1, maxZoom = 1, wantZoom = 1;
  String msg = 'Point at something, then tap Scan';
  Offset? subject, target;
  bool ready = false, busy = false;
  DateTime last = DateTime.now();

  @override
  void initState() {
    super.initState();
    open();
  }

  Future<void> open() async {
    try {
      final cams = await availableCameras();
      final back = cams.firstWhere(
          (x) => x.lensDirection == CameraLensDirection.back,
          orElse: () => cams.first);
      final ctl =
          CameraController(back, ResolutionPreset.high, enableAudio: false);
      await ctl.initialize();
      maxZoom = (await ctl.getMaxZoomLevel()).clamp(1.0, 4.0);
      if (!mounted) return;
      setState(() => c = ctl);
    } catch (e) {
      setState(() => msg = 'Camera error: $e');
    }
  }

  Future<void> stop() async {
    if (c!.value.isStreamingImages) await c!.stopImageStream();
    if (!mounted) return;
    setState(() {
      subject = null;
      target = null;
      ready = false;
      msg = 'Point at something, then tap Scan';
    });
  }

  Future<void> scan() async {
    if (c!.value.isStreamingImages) return stop();
    setState(() => msg = 'Scanning...');
    await c!.startImageStream(analyze);
  }

  void analyze(CameraImage img) {
    if (!mounted || DateTime.now().difference(last).inMilliseconds < 300) {
      return;
    }
    last = DateTime.now();
    final p = img.planes[0];
    const n = 32;
    int lum(int x, int y) {
      final sx = x * (img.width - 1) ~/ (n - 1);
      final sy = y * (img.height - 1) ~/ (n - 1);
      return p.bytes[sy * p.bytesPerRow + sx];
    }

    double mean = 0;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        mean += lum(x, y) / (n * n);
      }
    }
    final score = <double>[];
    double top = 0;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        final v = lum(x, y);
        final s = (v - mean).abs() * 0.5 +
            (v - lum(math.min(x + 1, n - 1), y)).abs() +
            (v - lum(x, math.min(y + 1, n - 1))).abs();
        score.add(s);
        top = math.max(top, s);
      }
    }
    double sx = 0, sy = 0, total = 0;
    for (var i = 0; i < score.length; i++) {
      if (score[i] > top * 0.5) {
        sx += (i % n) / (n - 1) * score[i];
        sy += (i ~/ n) / (n - 1) * score[i];
        total += score[i];
      }
    }
    if (total == 0) return;
    sx /= total;
    sy /= total;
    final turned = c!.description.sensorOrientation == 270;
    final found = turned ? Offset(sy, 1 - sx) : Offset(1 - sy, sx);

    if (target == null) {
      double spread = 0;
      for (var i = 0; i < score.length; i++) {
        if (score[i] > top * 0.5) {
          final dx = (i % n) / (n - 1) - sx;
          final dy = (i ~/ n) / (n - 1) - sy;
          spread += math.sqrt(dx * dx + dy * dy) * score[i] / total;
        }
      }
      wantZoom = spread < 0.2 ? math.min(maxZoom, zoom * 1.5) : zoom;
      target = Offset(found.dx < 0.5 ? 1 / 3 : 2 / 3,
          found.dy < 0.5 ? 1 / 3 : 2 / 3);
    }

    final d = found - target!;
    final tips = <String>[];
    if (d.dx.abs() > 0.07) tips.add(d.dx > 0 ? 'Move right' : 'Move left');
    if (d.dy.abs() > 0.07) tips.add(d.dy > 0 ? 'Tilt down' : 'Tilt up');
    if (wantZoom - zoom > 0.15) {
      tips.add('Zoom to ${wantZoom.toStringAsFixed(1)}x');
    }
    setState(() {
      subject = found;
      ready = tips.isEmpty;
      msg = ready ? 'Shoot now!' : tips.join(', ');
      if (mean < 60) msg = '$msg (low light)';
    });
  }

  Future<void> shoot() async {
    if (busy) return;
    busy = true;
    try {
      await stop();
      final photo = await c!.takePicture();
      if (!mounted) return;
      await Navigator.push(context,
          MaterialPageRoute(builder: (_) => Editor(photo.path)));
    } catch (e) {
      setState(() => msg = 'Error: $e');
    } finally {
      busy = false;
    }
  }

  @override
  void dispose() {
    c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const white = TextStyle(color: Colors.white, fontSize: 20);
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: c == null
            ? Center(child: Text(msg, style: white))
            : Column(children: [
                Expanded(
                    child: Center(
                        child: CameraPreview(c!,
                            child: CustomPaint(
                                painter: Guide(subject, target, ready))))),
                Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(msg, style: white)),
                Slider(
                    value: zoom,
                    min: 1,
                    max: maxZoom > 1 ? maxZoom : 1.01,
                    onChanged: (v) {
                      setState(() => zoom = v);
                      c!.setZoomLevel(v.clamp(1.0, maxZoom));
                    }),
                Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      FilledButton(onPressed: scan, child: const Text('Scan')),
                      FloatingActionButton.large(
                          onPressed: shoot, child: const Icon(Icons.camera)),
                    ]),
                const SizedBox(height: 16),
              ]),
      ),
    );
  }
}

const looks = <String, List<double>>{
  'Original': [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0],
  'Mono': [
    .21, .72, .07, 0, 0, .21, .72, .07, 0, 0, //
    .21, .72, .07, 0, 0, 0, 0, 0, 1, 0
  ],
  'Warm': [
    1.1, 0, 0, 0, 10, 0, 1, 0, 0, 0, //
    0, 0, .9, 0, -10, 0, 0, 0, 1, 0
  ],
  'Faded': [
    .85, 0, 0, 0, 30, 0, .85, 0, 0, 30, //
    0, 0, .85, 0, 30, 0, 0, 0, 1, 0
  ],
};

class Editor extends StatefulWidget {
  const Editor(this.path, {super.key});
  final String path;
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  String look = 'Original';
  bool saving = false;

  Future<void> save() async {
    setState(() => saving = true);
    final bar = ScaffoldMessenger.of(context);
    try {
      if (look == 'Original') {
        await Gal.putImage(widget.path);
      } else {
        final bytes = await File(widget.path).readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final img = (await codec.getNextFrame()).image;
        final rec = ui.PictureRecorder();
        Canvas(rec).drawImage(img, Offset.zero,
            Paint()..colorFilter = ColorFilter.matrix(looks[look]!));
        final out = await rec.endRecording().toImage(img.width, img.height);
        final data = await out.toByteData(format: ui.ImageByteFormat.png);
        await Gal.putImageBytes(data!.buffer.asUint8List());
      }
      bar.showSnackBar(const SnackBar(content: Text('Saved to gallery')));
      if (mounted) Navigator.pop(context);
    } catch (e) {
      bar.showSnackBar(SnackBar(content: Text('Could not save: $e')));
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(children: [
          Expanded(
              child: ColorFiltered(
                  colorFilter: ColorFilter.matrix(looks[look]!),
                  child: Image.file(File(widget.path)))),
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            for (final name in looks.keys)
              ChoiceChip(
                  label: Text(name),
                  selected: look == name,
                  onSelected: (_) => setState(() => look = name)),
          ]),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Retake')),
            FilledButton(
                onPressed: saving ? null : save,
                child: Text(saving ? 'Saving...' : 'Save')),
          ]),
          const SizedBox(height: 16),
        ]),
      ),
    );
  }
}

class Guide extends CustomPainter {
  Guide(this.subject, this.target, this.ready);
  final Offset? subject, target;
  final bool ready;

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = Colors.white54
      ..strokeWidth = 1;
    for (final k in [1, 2]) {
      canvas.drawLine(
          Offset(s.width * k / 3, 0), Offset(s.width * k / 3, s.height), p);
      canvas.drawLine(
          Offset(0, s.height * k / 3), Offset(s.width, s.height * k / 3), p);
    }
    p
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4;
    void ring(Offset o, double r, Color color) {
      p.color = color;
      canvas.drawCircle(Offset(o.dx * s.width, o.dy * s.height), r, p);
    }

    if (target != null) {
      ring(target!, 34, ready ? Colors.green : Colors.yellow);
    }
    if (subject != null) ring(subject!, 14, Colors.white);
  }

  @override
  bool shouldRepaint(Guide old) => true;
}
