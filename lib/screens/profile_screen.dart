import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../services/storage_service.dart';

/// 프로필 화면입니다.
/// 사진 추가, 텍스트 추가, 텍스트 크기 조절, 드래그 위치 이동을 지원합니다.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _picker = ImagePicker();
  final _name = TextEditingController(text: '사용자');
  final _overlayText = TextEditingController();
  bool _editing = false;
  String? _imagePath;
  double _textSize = 22;
  double _x = 90;
  double _y = 90;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _name.text = await StorageService.getString('profile_name') ?? '사용자';
    _imagePath = await StorageService.getString('profile_image');
    _overlayText.text = await StorageService.getString('profile_overlay_text') ?? '';
    _textSize = double.tryParse(await StorageService.getString('profile_overlay_size') ?? '') ?? 22;
    _x = double.tryParse(await StorageService.getString('profile_overlay_x') ?? '') ?? 90;
    _y = double.tryParse(await StorageService.getString('profile_overlay_y') ?? '') ?? 90;
    if (mounted) setState(() {});
  }

  Future<void> _pickImage() async {
    final picked = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 85);
    if (picked == null) return;
    setState(() => _imagePath = picked.path);
  }

  Future<void> _addText() async {
    final c = TextEditingController(text: _overlayText.text);
    await showDialog(context: context, builder: (_) => AlertDialog(
      title: const Text('사진 위 텍스트 추가'),
      content: TextField(controller: c, decoration: const InputDecoration(border: OutlineInputBorder(), hintText: '텍스트 입력')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
        TextButton(onPressed: () { setState(() => _overlayText.text = c.text); Navigator.pop(context); }, child: const Text('적용')),
      ],
    ));
  }

  Future<void> _save() async {
    await StorageService.saveString('profile_name', _name.text.trim().isEmpty ? '사용자' : _name.text.trim());
    if (_imagePath != null) await StorageService.saveString('profile_image', _imagePath!);
    await StorageService.saveString('profile_overlay_text', _overlayText.text.trim());
    await StorageService.saveString('profile_overlay_size', _textSize.toString());
    await StorageService.saveString('profile_overlay_x', _x.toString());
    await StorageService.saveString('profile_overlay_y', _y.toString());
    setState(() => _editing = false);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('프로필을 저장했어요')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('프로필'),
        actions: [TextButton(onPressed: () => setState(() => _editing = !_editing), child: Text(_editing ? '편집 취소' : '프로필 편집'))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Center(child: _imageEditor()),
          const SizedBox(height: 24),
          TextField(controller: _name, enabled: _editing, decoration: const InputDecoration(labelText: '이름', border: OutlineInputBorder())),
          const SizedBox(height: 18),
          if (_editing) ...[
            Row(children: [
              Expanded(child: ElevatedButton.icon(onPressed: _pickImage, icon: const Icon(Icons.image), label: const Text('사진 추가'))),
              const SizedBox(width: 12),
              Expanded(child: ElevatedButton.icon(onPressed: _addText, icon: const Icon(Icons.text_fields), label: const Text('텍스트 추가'))),
            ]),
            const SizedBox(height: 16),
            Text('텍스트 크기: ${_textSize.toStringAsFixed(0)}'),
            Slider(value: _textSize, min: 12, max: 52, divisions: 40, onChanged: (v) => setState(() => _textSize = v)),
          ],
          SizedBox(height: 52, child: ElevatedButton(onPressed: _save, child: const Text('저장'))),
        ],
      ),
    );
  }

  Widget _imageEditor() {
    return Container(
      width: 260,
      height: 260,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(color: Color(0xFFE8DDFF), shape: BoxShape.circle),
      child: Stack(children: [
        Positioned.fill(child: _imagePath != null && File(_imagePath!).existsSync() ? Image.file(File(_imagePath!), fit: BoxFit.cover) : const Center(child: Icon(Icons.person, size: 76))),
        if (_overlayText.text.trim().isNotEmpty)
          Positioned(
            left: _x,
            top: _y,
            child: GestureDetector(
              onPanUpdate: _editing ? (d) => setState(() { _x = (_x + d.delta.dx).clamp(0, 210); _y = (_y + d.delta.dy).clamp(0, 220); }) : null,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                color: Colors.black26,
                child: Text(_overlayText.text, style: TextStyle(color: Colors.white, fontSize: _textSize, fontWeight: FontWeight.bold)),
              ),
            ),
          ),
      ]),
    );
  }
}
