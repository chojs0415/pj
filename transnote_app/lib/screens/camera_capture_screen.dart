import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import '../models/staff_mode.dart';

/// 실시간 카메라 프리뷰 + 가이드선(1줄/2줄 프레임) 화면. 촬영하면 사진 바이트를
/// pop으로 돌려준다(취소하면 null).
///
/// 웹은 getUserMedia가 보안 컨텍스트(https:// 또는 localhost)에서만 동작해서, LAN IP로
/// http:// 접속하면 브라우저가 카메라 접근을 막는다 — 그 경우 아래 에러 화면이 뜬다.
/// 네이티브 앱(APK)은 이 제약이 없다.
class CameraCaptureScreen extends StatefulWidget {
  final StaffMode mode;
  const CameraCaptureScreen({super.key, required this.mode});

  @override
  State<CameraCaptureScreen> createState() => _CameraCaptureScreenState();
}

class _CameraCaptureScreenState extends State<CameraCaptureScreen> {
  CameraController? _controller;
  String? _error;
  bool _capturing = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (!mounted) return;
        setState(() => _error = '사용 가능한 카메라를 찾지 못했어요.');
        return;
      }
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(back, ResolutionPreset.high, enableAudio: false);
      await controller.initialize();
      if (!mounted) {
        controller.dispose();
        return;
      }
      setState(() => _controller = controller);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '카메라를 열지 못했어요.\n$e');
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _capturing) return;
    setState(() => _capturing = true);
    try {
      final file = await controller.takePicture();
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      Navigator.of(context).pop<Uint8List>(bytes);
    } catch (e) {
      if (!mounted) return;
      setState(() => _capturing = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('촬영에 실패했어요: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(child: _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.videocam_off_outlined, color: Colors.white54, size: 48),
              const SizedBox(height: 16),
              Text(_error!, style: const TextStyle(color: Colors.white), textAlign: TextAlign.center),
              const SizedBox(height: 20),
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                child: const Text('닫기'),
              ),
            ],
          ),
        ),
      );
    }

    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(child: CircularProgressIndicator(color: Colors.white));
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        CameraPreview(controller),
        IgnorePointer(child: _GuideOverlay(mode: widget.mode)),
        Positioned(
          top: 4,
          left: 4,
          child: IconButton(
            icon: const Icon(Icons.close, color: Colors.white, size: 28),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        Positioned(
          top: 12,
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                widget.mode == StaffMode.grand
                    ? '대보표 두 줄을 가이드 안에 맞춰주세요'
                    : '오선 한 줄을 가이드 안에 맞춰주세요',
                style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 20,
          child: Center(
            child: GestureDetector(
              onTap: _capture,
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _capturing ? Colors.white38 : Colors.white,
                  border: Border.all(color: Colors.white70, width: 4),
                ),
                child: _capturing
                    ? const Padding(
                        padding: EdgeInsets.all(20),
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : null,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 카메라 프리뷰 위에 반투명 어둡게 깔고, 가이드 영역(1개 또는 2개 사각형)만 밝게
/// 뚫어서 보여준다 — 사용자가 오선을 그 사각형 안에 맞춰 찍도록 유도.
class _GuideOverlay extends StatelessWidget {
  final StaffMode mode;
  const _GuideOverlay({required this.mode});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final guideWidth = w * 0.86;
        final left = (w - guideWidth) / 2;

        final List<Rect> rects;
        if (mode == StaffMode.single) {
          final guideHeight = h * 0.13;
          final top = (h - guideHeight) / 2;
          rects = [Rect.fromLTWH(left, top, guideWidth, guideHeight)];
        } else {
          final guideHeight = h * 0.115;
          final gap = h * 0.05;
          final totalH = guideHeight * 2 + gap;
          final top1 = (h - totalH) / 2;
          rects = [
            Rect.fromLTWH(left, top1, guideWidth, guideHeight),
            Rect.fromLTWH(left, top1 + guideHeight + gap, guideWidth, guideHeight),
          ];
        }

        return CustomPaint(size: Size(w, h), painter: _GuidePainter(rects: rects));
      },
    );
  }
}

class _GuidePainter extends CustomPainter {
  final List<Rect> rects;
  _GuidePainter({required this.rects});

  @override
  void paint(Canvas canvas, Size size) {
    final dimPath = Path()..addRect(Rect.fromLTWH(0, 0, size.width, size.height));
    for (final r in rects) {
      dimPath.addRRect(RRect.fromRectAndRadius(r, const Radius.circular(10)));
    }
    dimPath.fillType = PathFillType.evenOdd;
    canvas.drawPath(dimPath, Paint()..color = Colors.black.withValues(alpha: 0.5));

    final borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    for (final r in rects) {
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(10)), borderPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _GuidePainter old) => old.rects != rects;
}
