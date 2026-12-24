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
          (x)
