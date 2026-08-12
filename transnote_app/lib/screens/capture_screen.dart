import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../data/samples.dart';
import '../models/staff_mode.dart';
import '../services/audio_service.dart';
import '../services/omr_service.dart';
import '../widgets/notation_widget.dart';
import '../widgets/piano_widget.dart';
import 'camera_capture_screen.dart';

/// 악보 촬영/갤러리 선택 → server.py `/api/recognize`로 실제 OMR 변환까지 담당하는 화면.
/// 서버가 안 켜져 있거나 연결이 안 되면 에러를 정직하게 보여주고 사진은 그대로 유지한다
/// (거짓으로 성공한 척하지 않음).
class CaptureScreen extends StatefulWidget {
  const CaptureScreen({super.key});

  @override
  State<CaptureScreen> createState() => _CaptureScreenState();
}

enum _Stage { empty, recognizing, result, error }

class _CaptureScreenState extends State<CaptureScreen> {
  final _picker = ImagePicker();
  final _omr = const OmrService();
  final _pianoController = PianoController();

  Uint8List? _imageBytes;
  _Stage _stage = _Stage.empty;
  String? _pickError;
  String? _omrError;
  Sample? _result;
  StaffMode _staffMode = StaffMode.single;

  @override
  void dispose() {
    _pianoController.dispose();
    super.dispose();
  }

  Future<void> _startCapture(ImageSource source) async {
    final mode = await _pickStaffMode();
    if (mode == null || !mounted) return;
    setState(() => _staffMode = mode);
    if (source == ImageSource.camera) {
      await _captureWithGuide();
    } else {
      await _pick(source);
    }
  }

  /// 가이드선이 그려진 커스텀 카메라 화면으로 촬영 (image_picker의 OS 카메라 앱 대신).
  Future<void> _captureWithGuide() async {
    setState(() => _pickError = null);
    try {
      final bytes = await Navigator.of(context).push<Uint8List>(
        MaterialPageRoute(builder: (_) => CameraCaptureScreen(mode: _staffMode)),
      );
      if (bytes == null || !mounted) return;
      setState(() {
        _imageBytes = bytes;
        _result = null;
        _omrError = null;
      });
      await _recognize();
    } catch (e) {
      if (!mounted) return;
      setState(() => _pickError = '촬영에 실패했어요.');
    }
  }

  Future<StaffMode?> _pickStaffMode() {
    return showModalBottomSheet<StaffMode>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('몇 줄짜리 악보인가요?', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                '촬영 범위를 여기에 맞춰주세요',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              _StaffModeOption(
                icon: Icons.piano_outlined,
                title: '오른손 1개 (한 줄)',
                subtitle: '높은음자리 오선 한 줄만 있는 악보',
                onTap: () => Navigator.of(context).pop(StaffMode.single),
              ),
              const SizedBox(height: 10),
              _StaffModeOption(
                icon: Icons.piano,
                title: '대보표 2개 (두 줄)',
                subtitle: '높은음자리+낮은음자리, 양손 악보',
                onTap: () => Navigator.of(context).pop(StaffMode.grand),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pick(ImageSource source) async {
    setState(() => _pickError = null);
    try {
      final file = await _picker.pickImage(source: source, imageQuality: 90);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _imageBytes = bytes;
        _result = null;
        _omrError = null;
      });
      await _recognize();
    } catch (e) {
      if (!mounted) return;
      setState(() => _pickError = '사진을 가져오지 못했어요. 카메라/갤러리 권한을 확인해주세요.');
    }
  }

  Future<void> _recognize() async {
    final bytes = _imageBytes;
    if (bytes == null) return;
    setState(() {
      _stage = _Stage.recognizing;
      _omrError = null;
    });
    try {
      final sample = await _omr.recognize(bytes);
      if (!mounted) return;
      setState(() {
        _result = sample;
        _stage = _Stage.result;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _omrError = e is OmrException ? e.message : '인식 중 알 수 없는 오류가 발생했어요.';
        _stage = _Stage.error;
      });
    }
  }

  void _reset() {
    setState(() {
      _imageBytes = null;
      _result = null;
      _omrError = null;
      _stage = _Stage.empty;
    });
  }

  void _playNote(String pitch) {
    audioService.playNote(pitch);
    _pianoController.flashCorrect(pitch);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('악보 촬영')),
      body: SafeArea(
        child: _imageBytes == null ? _buildEmpty(context) : _buildAfterPick(context),
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.camera_alt_outlined, size: 72, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 16),
          const Text(
            '악보를 촬영하거나 갤러리에서 사진을 선택하세요',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16),
          ),
          const SizedBox(height: 32),
          FilledButton.icon(
            onPressed: () => _startCapture(ImageSource.camera),
            icon: const Icon(Icons.camera_alt),
            label: const Text('촬영하기'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _startCapture(ImageSource.gallery),
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('갤러리에서 선택'),
          ),
          if (_pickError != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                _pickError!,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAfterPick(BuildContext context) {
    if (_stage == _Stage.result && _result != null) {
      return _buildResult(context, _result!);
    }
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Chip(
              avatar: Icon(
                _staffMode == StaffMode.grand ? Icons.piano : Icons.piano_outlined,
                size: 18,
              ),
              label: Text(_staffMode == StaffMode.grand ? '대보표 2개 (두 줄)' : '오른손 1개 (한 줄)'),
              visualDensity: VisualDensity.compact,
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.memory(_imageBytes!, fit: BoxFit.contain, width: double.infinity),
            ),
          ),
          const SizedBox(height: 16),
          if (_stage == _Stage.recognizing) _buildRecognizingBanner(context),
          if (_stage == _Stage.error) _buildErrorBanner(context),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _reset,
                  icon: const Icon(Icons.refresh),
                  label: const Text('다시 찍기'),
                ),
              ),
              if (_stage == _Stage.error) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _recognize,
                    icon: const Icon(Icons.replay),
                    label: const Text('다시 시도'),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRecognizingBanner(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text('악보 인식 중이에요…', style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 20, color: Theme.of(context).colorScheme.onErrorContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _omrError ?? '인식에 실패했어요.',
              style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResult(BuildContext context, Sample sample) {
    // 촬영 전 고른 모드를 존중한다 — 서버는 항상 인식된 걸 다 돌려주지만, "한 줄만
    // 찍었다"고 골랐으면 대보표가 인식됐어도 오른손 줄만 보여준다.
    final showGrand = _staffMode == StaffMode.grand && sample.staves != null;
    final fellBackToSingle = _staffMode == StaffMode.grand && sample.staves == null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            children: [
              const Icon(Icons.check_circle, color: Color(0xFF3DBE64)),
              const SizedBox(width: 8),
              Expanded(
                child: Text('변환 완료 — ${sample.title}',
                    style: Theme.of(context).textTheme.titleMedium),
              ),
              TextButton.icon(
                onPressed: _reset,
                icon: const Icon(Icons.refresh),
                label: const Text('다시 찍기'),
              ),
            ],
          ),
        ),
        if (fellBackToSingle)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              '대보표(두 줄)가 인식되지 않아 한 줄로 표시해요.',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: showGrand
                ? GrandStaffWidget(
                    staves: sample.staves!,
                    onNoteTap: (clef, i, note) {
                      if (note.isRest) return;
                      _playNote(note.pitch);
                    },
                  )
                : NotationWidget(
                    notes: sample.notes,
                    onNoteTap: (i, note) {
                      if (note.isRest) return;
                      _playNote(note.pitch);
                    },
                  ),
          ),
        ),
        PianoDock(
          child: PianoWidget(controller: _pianoController, onKeyPress: _playNote),
        ),
      ],
    );
  }
}

class _StaffModeOption extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _StaffModeOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}
