import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import '../services/storage_service.dart';

class FraudCheckScreen extends StatefulWidget {
  const FraudCheckScreen({super.key});

  @override
  State<FraudCheckScreen> createState() => _FraudCheckScreenState();
}

class _FraudCheckScreenState extends State<FraudCheckScreen> {
  final _firestore = FirebaseFirestore.instance;
  final _textController = TextEditingController();
  String? _userId;
  bool _submitting = false;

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
    _textController.dispose();
    super.dispose();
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

  Future<void> _submit() async {
    final text = _textController.text.trim();
    final hasAttachment = _attachedFileBase64 != null;
    if ((text.isEmpty && !hasAttachment) || _submitting || _userId == null) return;

    setState(() => _submitting = true);
    try {
      await _firestore.collection('fraud_checks').add({
        'uid': _userId,
        'contract_text': text,
        if (hasAttachment) 'file_base64': _attachedFileBase64,
        if (hasAttachment) 'file_type': _attachedFileType,
        'created_at': FieldValue.serverTimestamp(),
      });
      _textController.clear();
      _removeAttachment();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('계약서 분석을 요청했어요! 잠시 후 아래 목록에 결과가 나타나요 📋')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('요청 실패: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Color _riskColor(int score) {
    if (score >= 70) return const Color(0xFFE53935);
    if (score >= 30) return const Color(0xFFFB8C00);
    return const Color(0xFF43A047);
  }

  Color _severityColor(String? severity) {
    switch (severity) {
      case 'high':
        return const Color(0xFFE53935);
      case 'medium':
        return const Color(0xFFFB8C00);
      case 'low':
        return const Color(0xFF43A047);
      default:
        return const Color(0xFF8A8078);
    }
  }

  void _showReportDetail(Map<String, dynamic> data) {
    final status = data['status'] as String? ?? 'completed';
    final riskScore = (data['risk_score'] as num?)?.toInt() ?? 0;
    final summary = data['summary'] as String? ?? '';
    final rawClauses = data['unfair_clauses'] as List<dynamic>? ?? [];
    final clauses = rawClauses.map((c) => Map<String, dynamic>.from(c as Map)).toList();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
              20, 16, 20, MediaQuery.of(sheetCtx).viewInsets.bottom + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE0D8F4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (status == 'error')
                const Row(children: [
                  Icon(Icons.error_outline, color: Color(0xFF8A8078)),
                  SizedBox(width: 8),
                  Text('분석에 실패했어요', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
                ])
              else
                Row(children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: _riskColor(riskScore).withOpacity(0.15),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Text('$riskScore',
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: _riskColor(riskScore))),
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text('계약서 분석 결과',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
                  ),
                ]),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 400),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(summary,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, height: 1.4)),
                      if (clauses.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        const Text('⚠️ 상세 검증 내용',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                        const SizedBox(height: 8),
                        ...clauses.map((c) {
                          final sevColor = _severityColor(c['severity'] as String?);
                          return Container(
                              key: ValueKey(c['clause']),
                              margin: const EdgeInsets.only(bottom: 10),
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                color: sevColor.withOpacity(0.06),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: sevColor.withOpacity(0.4)),
                              ),
                              child: Theme(
                                data: Theme.of(context)
                                    .copyWith(dividerColor: Colors.transparent),
                                child: ExpansionTile(
                                  shape: const Border(),
                                  collapsedShape: const Border(),
                                  backgroundColor: Colors.transparent,
                                  collapsedBackgroundColor: Colors.transparent,
                                  tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                                  childrenPadding:
                                      const EdgeInsets.fromLTRB(12, 0, 12, 12),
                                  title: Row(children: [
                                    Expanded(
                                      child: Text(
                                        c['clause'] ?? '',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold, fontSize: 13),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: sevColor.withOpacity(0.15),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        c['severity'] ?? '',
                                        style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: sevColor),
                                      ),
                                    ),
                                  ]),
                                  children: [
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(c['reason'] ?? '',
                                          style:
                                              const TextStyle(fontSize: 12.5, height: 1.4)),
                                    ),
                                  ],
                                ),
                              ),
                            );
                        }),
                      ],
                      const SizedBox(height: 8),
                      const Text(
                        '※ 이 분석은 참고용이며 법률 자문이 아닙니다. 중요한 계약은 전문가(변호사) 상담을 권장합니다.',
                        style: TextStyle(fontSize: 11, color: Color(0xFF8A8078)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(sheetCtx),
                  child: const Text('닫기'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _deleteReport(String docId) async {
    if (_userId == null) return;
    await _firestore
        .collection('users')
        .doc(_userId)
        .collection('fraud_reports')
        .doc(docId)
        .delete();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;

    if (_userId == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Row(children: [
          Text('🕵️', style: TextStyle(fontSize: 20)),
          SizedBox(width: 8),
          Text('계약서 사기 검사', style: TextStyle(fontWeight: FontWeight.bold)),
        ]),
        elevation: 0,
      ),
      body: Column(
        children: [
          Container(
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: dark ? const Color(0xFF2C2824) : Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 16, offset: const Offset(0, 4)),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '계약서 내용을 붙여넣거나, 사진/PDF로 첨부해주세요.',
                  style: TextStyle(fontSize: 13, color: Color(0xFF8A8078)),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _textController,
                  maxLines: 4,
                  minLines: 2,
                  decoration: InputDecoration(
                    hintText: '조항 내용을 붙여넣으세요 (선택)',
                    filled: true,
                    fillColor: dark ? const Color(0xFF3A3632) : const Color(0xFFF7F5FB),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    contentPadding: const EdgeInsets.all(14),
                  ),
                ),
                if (_attachedFileName != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEDE9FF),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF8B7CF6)),
                    ),
                    child: Row(children: [
                      Icon(
                        _attachedFileType == 'pdf' ? Icons.picture_as_pdf : Icons.image,
                        color: const Color(0xFF8B7CF6),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_attachedFileName!,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: _removeAttachment,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ]),
                  ),
                ],
                const SizedBox(height: 12),
                Row(children: [
                  OutlinedButton.icon(
                    onPressed: _submitting ? null : _pickFile,
                    icon: const Icon(Icons.attach_file, size: 18),
                    label: const Text('첨부'),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFF8B7CF6)),
                      foregroundColor: const Color(0xFF8B7CF6),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _submitting ? null : _submit,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF8B7CF6),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: _submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Text('검사하기',
                              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ]),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('검사 기록', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: _firestore
                  .collection('users')
                  .doc(_userId)
                  .collection('fraud_reports')
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(child: Text('오류: ${snapshot.error}'));
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }

                final docs = [...snapshot.data!.docs]..sort((a, b) {
                    final aTime = (a.data() as Map)['created_at'];
                    final bTime = (b.data() as Map)['created_at'];
                    if (aTime == null && bTime == null) return 0;
                    if (aTime == null) return -1; // 방금 생성돼 아직 서버 시각이 없으면 맨 위
                    if (bTime == null) return 1;
                    return (bTime as Timestamp).compareTo(aTime as Timestamp);
                  });

                if (docs.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Column(
                      children: [
                        const Text('📋', style: TextStyle(fontSize: 40)),
                        const SizedBox(height: 12),
                        Text('아직 검사한 계약서가 없어요',
                            style: TextStyle(color: Colors.grey.shade500)),
                      ],
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  itemCount: docs.length,
                  itemBuilder: (context, i) {
                    final doc = docs[i];
                    final data = doc.data() as Map<String, dynamic>;
                    final status = data['status'] as String? ?? 'completed';
                    final isError = status == 'error';
                    final riskScore = (data['risk_score'] as num?)?.toInt() ?? 0;
                    final summary = data['summary'] as String? ?? '';

                    return Dismissible(
                      key: ValueKey(doc.id),
                      direction: DismissDirection.endToStart,
                      onDismissed: (_) => _deleteReport(doc.id),
                      background: Container(
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: Colors.red.shade100,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: const Icon(Icons.delete_outline, color: Colors.red),
                      ),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Theme.of(context).cardColor,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: isError
                                      ? const Color(0xFF8A8078).withOpacity(0.12)
                                      : _riskColor(riskScore).withOpacity(0.15),
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: isError
                                      ? const Icon(Icons.error_outline,
                                          size: 18, color: Color(0xFF8A8078))
                                      : Text('$riskScore',
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13,
                                              color: _riskColor(riskScore))),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  isError ? '분석 실패' : summary,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 14, fontWeight: FontWeight.w600, height: 1.4),
                                ),
                              ),
                            ]),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: () => _showReportDetail(data),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('더보기',
                                        style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFF8B7CF6))),
                                    Icon(Icons.chevron_right, size: 16, color: Color(0xFF8B7CF6)),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
