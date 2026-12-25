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

// r, g, b multipliers, then r, g, b offsets
List<double> tone(double r, double g, double b,
        [double x = 0, double y = 0, double z = 0]) =>
    [r, 0, 0, 0, x, 0, g, 0, 0, y, 0, 0, b, 0, z, 0, 0, 0, 1, 0];

// same black and white mix on all three channels
List<double> gray(double k, double off) => [
      for (var i = 0; i < 3; i++) ...[.21 * k, .72 * k, .07 * k, 0, off],
      0, 0, 0, 1, 0
    ];

final looks = <String, List<double>>{
  'Original': tone(1, 1, 1),
  'Vivid': [
    1.32, -.29, -.03, 0, 0, -.08, 1.11, -.03, 0, 0, //
    -.08, -.29, 1.37, 0, 0, 0, 0, 0, 1, 0
  ],
  'Warm': tone(1.1, 1, .9, 10, 0, -10),
  'Cool': tone(.9, 1, 1.15, -5, 0, 12),
  'Sunset': tone(1.2, 1, .8, 10),
  'Golden': tone(1.15, 1.05, .75, 8, 4),
  'Peach': tone(1.08, 1, .92, 18, 8, 8),
  'Bright': tone(1.05, 1.05, 1.05, 20, 20, 20),
  'Faded': tone(.85, .85, .85, 30, 30, 30),
  'Pastel': tone(.82, .84, .82, 38, 38, 42),
  'Lavender': tone(1.02, .95, 1.05, 12, 5, 20),
  'Matcha': tone(.92, 1.05, .85, 5, 10, 5),
  'Teal': tone(.9, 1.02, 1.05, -8, 3, 12),
  'Cinema': tone(1.15, 1.05, .95, -12, -5, 8),
  'Moody': tone(.9, .9, .95, -15, -12, -5),
  'Retro': tone(1.05, .95, .7, 14, 5, 25),
  'Vintage': tone(.95, .88, .72, 18, 10, 12),
  'Sepia': [
    .39, .77, .19, 0, 0, .35, .69, .17, 0, 0, //
    .27, .53, .13, 0, 0, 0, 0, 0, 1, 0
  ],
  'Mono': gray(1, 0),
  'Noir': gray(1.3, -38),
};

const frames = ['No frame', 'White', 'Polaroid', 'Film'];

Size framedSize(ui.Image img, int frame) {
  final w = img.width.toDouble(), h = img.height.toDouble(), b = w * .05;
  if (frame == 1) return Size(w + 2 * b, h + 2 * b);
  if (frame == 2) return Size(w + 2 * b, h + 6 * b);
  if (frame == 3) return Size(w + 4 * b, h);
  return Size(w, h);
}

void drawShot(Canvas canvas, ui.Image img, String look, int frame) {
  final size = framedSize(img, frame);
  final b = img.width * .05;
  canvas.drawRect(Offset.zero & size,
      Paint()..color = frame == 3 ? Colors.black : Colors.white);
  final at = frame == 0
      ? Offset.zero
      : frame == 3
          ? Offset(2 * b, 0)
          : Offset(b, b);
  canvas.drawImage(
      img, at, Paint()..colorFilter = ColorFilter.matrix(looks[look]!));
  if (frame == 3) {
    final hole = Paint()..color = Colors.white;
    for (var y = b / 2; y + b < size.height; y += 2 * b) {
      canvas.drawRect(Rect.fromLTWH(b / 2, y, b, b), hole);
      canvas.drawRect(Rect.fromLTWH(size.width - 1.5 * b, y, b, b), hole);
    }
  }
}

class Editor extends StatefulWidget {
  const Editor(this.path, {super.key});
  final String path;
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  ui.Image? img;
  String look = 'Original';
  int frame = 0;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final bytes = await File(widget.path).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final decoded = (await codec.getNextFrame()).image;
    if (mounted) setState(() => img = decoded);
  }

  Future<void> save() async {
    setState(() => saving = true);
    final bar = ScaffoldMessenger.of(context);
    try {
      if (look == 'Original' && frame == 0) {
        await Gal.putImage(widget.path);
      } else {
        final size = framedSize(img!, frame);
        final rec = ui.PictureRecorder();
        drawShot(Canvas(rec), img!, look, frame);
        final out = await rec
            .endRecording()
            .toImage(size.width.round(), size.height.round());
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

  Widget strip(List<Widget> chips) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(spacing: 8, children: chips));

  Widget chip(String label, bool on, VoidCallback pick) => ChoiceChip(
      label: Text(label),
      selected: on,
      onSelected: (_) => setState(pick));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(children: [
          Expanded(
              child: img == null
                  ? const Center(child: CircularProgressIndicator())
                  : Center(
                      child: FittedBox(
                          child: CustomPaint(
                              size: framedSize(img!, frame),
                              painter: Shot(img!, look, frame))))),
          const SizedBox(height: 12),
          strip([
            for (final name in looks.keys)
              chip(name, look == name, () => look = name),
          ]),
          strip([
            for (var i = 0; i < frames.length; i++)
              chip(frames[i], frame == i, () => frame = i),
          ]),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Retake')),
            FilledButton(
                onPressed: saving || img == null ? null : save,
                child: Text(saving ? 'Saving...' : 'Save')),
          ]),
          const SizedBox(height: 16),
        ]),
      ),
    );
  }
}

class Shot extends CustomPainter {
  Shot(this.img, this.look, this.frame);
  final ui.Image img;
  final String look;
  final int frame;

  @override
  void paint(Canvas canvas, Size size) => drawShot(canvas, img, look, frame);

  @override
  bool shouldRepaint(Shot old) => old.look != look || old.frame != frame;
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
