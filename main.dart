import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(debugShowCheckedModeBanner: false, home: Cam()));
}

class Cam extends StatefulWidget {
  const Cam({super.key});
  @override
  State<Cam> createState() => _CamState();
}

class _CamState extends State<Cam> {
  CameraController? c;
  double zoom = 1, maxZoom = 1;
  String msg = 'Opening camera...';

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

  Future<void> shoot() async {
    try {
      await c!.takePicture();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Photo captured (test only)')));
    } catch (e) {
      setState(() => msg = 'Error: $e');
    }
  }

  @override
  void dispose() {
    c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: c == null
            ? Center(
                child: Text(msg, style: const TextStyle(color: Colors.white)))
            : Column(children: [
                Expanded(
                    child: Center(
                        child: CameraPreview(c!,
                            child: CustomPaint(painter: Grid())))),
                Slider(
                    value: zoom,
                    min: 1,
                    max: maxZoom > 1 ? maxZoom : 1.01,
                    onChanged: (v) {
                      setState(() => zoom = v);
                      c!.setZoomLevel(v.clamp(1.0, maxZoom));
                    }),
                FloatingActionButton.large(
                    onPressed: shoot, child: const Icon(Icons.camera)),
                const SizedBox(height: 16),
              ]),
      ),
    );
  }
}

class Grid extends CustomPainter {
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
  }

  @override
  bool shouldRepaint(Grid old) => false;
}
