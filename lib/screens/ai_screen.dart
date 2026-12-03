import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import '../services/storage_service.dart';
import 'fraud_check_screen.dart';

class AiScreen extends StatefulWidget {
  const AiScreen({super.key});

  @override
  State<AiScreen> createState() => _AiScreenState();
}

class _AiScreenState extends State<AiScreen> {
  final _firestore = FirebaseFirestore.instance;
  final _input = TextEditingController();
  final _scrollController = ScrollController();
  String? _userId;
  bool _sending = false;
  bool _waitingAI = false;

  String? _attachedFileName;
  String? _attachedFileBase64;
  String? _attachedFileType;

  @override
  void initState() {
    super.initState();
    _loadUserId();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _input.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _loadUserId() async {
    final id = await StorageService.getString('user_login_id');
    if (mounted) setState(() => _userId = (id?.isNotEmpty == true) ? id : 'guest');
  }

  Future<Uint8List> _compressImage(Uint8List bytes) async {
    const maxBytes = 650 * 1024;
    if (bytes.length <= maxBytes) return bytes;
    for (final quality in [80, 60, 40, 25]) {
      final result = await FlutterImageCompress.compressWithList(
        bytes,
        quality: quality,
        minWidth: 1280,
        minHeight: 1280,
      );
      if (result.length <= maxBytes) return result;
    }
    return await FlutterImageCompress.compressWithList(bytes, quality: 15);
  }

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;

    final file = result.files.first;
    if (file.bytes == null) return;

    final ext = file.extension?.toLowerCase() ?? '';
    final fileType = (ext == 'pdf') ? 'pdf' : 'image';

    Uint8List bytes = file.bytes!;

    if (fileType == 'image') {
      bytes = await _compressImage(bytes);
    }

    // Firestore 문서 한도 ~1MB (base64 오버헤드 포함)
    if (bytes.length > 700 * 1024) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('파일이 너무 큽니다. PDF는 최대 700KB까지 지원합니다.')),
        );
      }
      return;
    }

    setState(() {
      _attachedFileName = file.name;
      _attachedFileBase64 = base64Encode(bytes);
      _attachedFileType = fileType;
    });
  }

  void _removeAttachment() {
    setState(() {
      _attachedFileName = null;
      _attachedFileBase64 = null;
      _attachedFileType = null;
    });
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    final hasAttachment = _attachedFileBase64 != null;

    if ((text.isEmpty && !hasAttachment) || _sending || _waitingAI || _userId == null) return;
    setState(() => _sending = true);

    final query = text.isNotEmpty
        ? text
        : (_attachedFileType == 'pdf' ? 'PDF 내용을 요약해줘' : '사진 내용을 요약해줘');

    final displayMsg = hasAttachment
        ? (text.isNotEmpty ? '$text\n📎 $_attachedFileName' : '📎 $_attachedFileName')
        : text;

    _input.clear();
    final cachedBase64 = _attachedFileBase64;
    final cachedType = _attachedFileType;
    final cachedName = _attachedFileName;

    setState(() {
      _attachedFileName = null;
      _attachedFileBase64 = null;
      _attachedFileType = null;
    });

    bool success = false;
    try {
      await _firestore.collection('chat_history').add({
        'message': displayMsg,
        'sender': 'user',
        'uid': _userId,
        'created_at': FieldValue.serverTimestamp(),
      });

      await _firestore.collection('user_queries').add({
        'query': query,
        'uid': _userId,
        'target_task_id': null,
        'file_base64': cachedBase64,
        'file_name': cachedName,
        'file_type': cachedType,
        'created_at': FieldValue.serverTimestamp(),
      });
      success = true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('전송 실패: $e')),
        );
      }
    } finally {
      if (mounted) setState(() {
        _sending = false;
        if (success) _waitingAI = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;

    if (_userId == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Text('🐣', style: TextStyle(fontSize: 22)),
            SizedBox(width: 8),
            Text('AI 핑이', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        elevation: 0,
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(
            icon: const Icon(Icons.privacy_tip_outlined),
            tooltip: '계약서 사기 검사',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const FraudCheckScreen()),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: _firestore
                  .collection('chat_history')
                  .where('uid', isEqualTo: _userId)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(child: Text('오류: ${snapshot.error}'));
                }

                final allDocs = [...(snapshot.data?.docs ?? [])]..sort((a, b) {
                    final aTime = (a.data() as Map)['created_at'];
                    final bTime = (b.data() as Map)['created_at'];
                    if (aTime == null && bTime == null) return 0;
                    if (aTime == null) return 1;   // null → 맨 뒤(가장 최신)
                    if (bTime == null) return -1;
                    return (aTime as Timestamp).compareTo(bTime as Timestamp);
                  });
                final docs = allDocs.length > 50
                    ? allDocs.sublist(allDocs.length - 50)
                    : allDocs;

                // 새 AI 메시지 감지 → 타이핑 인디케이터 해제
                // 메시지 개수를 세서 비교하면(이전 방식) 리스너가 여러 번 겹쳐 발동할 때
                // 카운트가 어긋나서 답장이 온 뒤에도 인디케이터가 영영 안 사라지는 문제가 있었다.
                // 대신 "가장 최근 메시지가 ai인가"만 직접 확인하면 어떤 순서로 몇 번을 다시
                // 빌드하든 항상 같은 결론이 나와 어긋날 일이 없다.
                final newestIsAi = docs.isNotEmpty && (docs.last.data() as Map)['sender'] == 'ai';
                if (_waitingAI && newestIsAi) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) setState(() => _waitingAI = false);
                  });
                }

                _scrollToBottom();

                if (docs.isEmpty && !_waitingAI) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 80, height: 80,
                          decoration: const BoxDecoration(
                            color: Color(0xFFEDE9FF),
                            shape: BoxShape.circle,
                          ),
                          child: const Center(
                            child: Text('🐣', style: TextStyle(fontSize: 42)),
                          ),
                        ),
                        const SizedBox(height: 18),
                        const Text('안녕하세요! 저는 핑이예요 😊',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        Text('일정을 추가하거나 무엇이든 물어보세요!',
                          style: TextStyle(fontSize: 14, color: dark ? Colors.white54 : Colors.black45)),
                      ],
                    ),
                  );
                }

                final itemCount = docs.length + (_waitingAI ? 1 : 0);

                return ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  itemCount: itemCount,
                  itemBuilder: (context, i) {
                    // 타이핑 인디케이터 (마지막 아이템)
                    if (_waitingAI && i == itemCount - 1) {
                      return _buildTypingIndicator(dark);
                    }

                    final data = docs[i].data() as Map<String, dynamic>;
                    final isUser = data['sender'] == 'user';
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (!isUser) ...[
                            Container(
                              width: 32, height: 32,
                              decoration: const BoxDecoration(
                                color: Color(0xFFEDE9FF),
                                shape: BoxShape.circle,
                              ),
                              child: const Center(child: Text('🐣', style: TextStyle(fontSize: 16))),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                              constraints: const BoxConstraints(maxWidth: 280),
                              decoration: BoxDecoration(
                                color: isUser
                                    ? const Color(0xFFAD9EF8)
                                    : (dark ? const Color(0xFF2C2824) : Colors.white),
                                borderRadius: BorderRadius.only(
                                  topLeft: const Radius.circular(20),
                                  topRight: const Radius.circular(20),
                                  bottomLeft: Radius.circular(isUser ? 20 : 4),
                                  bottomRight: Radius.circular(isUser ? 4 : 20),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.06),
                                    blurRadius: 10,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Text(
                                data['message'] ?? '',
                                style: TextStyle(
                                  color: isUser ? Colors.white : (dark ? Colors.white : Colors.black87),
                                  fontSize: 15,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),

          // 첨부 파일 미리보기
          if (_attachedFileName != null)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFEDE9FF),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF8B7CF6)),
              ),
              child: Row(
                children: [
                  Icon(
                    _attachedFileType == 'pdf' ? Icons.picture_as_pdf : Icons.image,
                    color: const Color(0xFF8B7CF6),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _attachedFileName!,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: _removeAttachment,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
            ),

          // 입력창
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
            decoration: BoxDecoration(
              color: dark ? const Color(0xFF1C1C1E) : Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 10,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.attach_file, color: Color(0xFF8B7CF6)),
                  onPressed: _sending ? null : _pickFile,
                  tooltip: '사진 / PDF 첨부',
                ),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: dark ? const Color(0xFF2C2C2E) : const Color(0xFFF5F5F5),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: TextField(
                      controller: _input,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: '메시지를 입력하세요',
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: (_sending || _waitingAI) ? null : _send,
                  child: Container(
                    width: 46, height: 46,
                    decoration: BoxDecoration(
                      color: (_sending || _waitingAI) ? Colors.grey : const Color(0xFF8B7CF6),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _sending ? Icons.hourglass_empty : Icons.send_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTypingIndicator(bool dark) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Container(
            width: 32, height: 32,
            decoration: const BoxDecoration(
              color: Color(0xFFEDE9FF),
              shape: BoxShape.circle,
            ),
            child: const Center(child: Text('🐣', style: TextStyle(fontSize: 16))),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            decoration: BoxDecoration(
              color: dark ? const Color(0xFF2C2824) : Colors.white,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(20),
                topRight: Radius.circular(20),
                bottomLeft: Radius.circular(4),
                bottomRight: Radius.circular(20),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.06),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: const _TypingDots(),
          ),
        ],
      ),
    );
  }
}

class _TypingDots extends StatefulWidget {
  const _TypingDots();
  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots> with TickerProviderStateMixin {
  final List<AnimationController> _controllers = [];
  final List<Animation<double>> _anims = [];

  @override
  void initState() {
    super.initState();
    for (int i = 0; i < 3; i++) {
      final ctrl = AnimationController(
        duration: const Duration(milliseconds: 500),
        vsync: this,
      );
      _controllers.add(ctrl);
      _anims.add(Tween<double>(begin: 0, end: -6).animate(
        CurvedAnimation(parent: ctrl, curve: Curves.easeInOut),
      ));
      Future.delayed(Duration(milliseconds: i * 160), () {
        if (mounted) ctrl.repeat(reverse: true);
      });
    }
  }

  @override
  void dispose() {
    for (final c in _controllers) c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (i) => AnimatedBuilder(
        animation: _anims[i],
        builder: (_, __) => Transform.translate(
          offset: Offset(0, _anims[i].value),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: 8, height: 8,
            decoration: const BoxDecoration(
              color: Color(0xFF8B7CF6),
              shape: BoxShape.circle,
            ),
          ),
        ),
      )),
    );
  }
}
