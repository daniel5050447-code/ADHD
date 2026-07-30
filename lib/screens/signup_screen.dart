import 'package:flutter/material.dart';
import '../services/storage_service.dart';

/// 회원가입 화면입니다.
class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _id = TextEditingController();
  final _pw = TextEditingController();
  final _email = TextEditingController();
  final _name = TextEditingController();
  final _birth = TextEditingController();
  final _phone = TextEditingController();
  String _carrier = 'SKT';
  bool _male = true;
  bool _korean = true;

  Future<void> _save() async {
    await StorageService.saveString('user_login_id', _id.text.trim());
    await StorageService.saveString('user_login_password', _pw.text.trim());
    await StorageService.saveString('profile_name', _name.text.trim().isEmpty ? '사용자' : _name.text.trim());
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('회원가입 완료')));
  }

  @override
  Widget build(BuildContext context) {
    final carriers = ['SKT', 'KT', 'LG U+', '알뜰폰 SKT', '알뜰폰 KT', '알뜰폰 LG U+'];
    return Scaffold(
      appBar: AppBar(title: const Text('회원가입')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Align(alignment: Alignment.centerRight, child: Text('실명 인증된 아이디로 가입')),
          const SizedBox(height: 14),
          _field(_id, '아이디'),
          _field(_pw, '비밀번호', obscure: true),
          _field(_email, '[선택] 이메일주소'),
          const SizedBox(height: 18),
          _field(_name, '이름'),
          _field(_birth, '생년월일 8자리'),
          DropdownButtonFormField<String>(
            value: _carrier,
            decoration: const InputDecoration(labelText: '통신사 선택', border: OutlineInputBorder()),
            items: carriers.map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
            onChanged: (v) => setState(() => _carrier = v ?? 'SKT'),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: ChoiceChip(label: const Text('남자'), selected: _male, onSelected: (_) => setState(() => _male = true))),
            Expanded(child: ChoiceChip(label: const Text('여자'), selected: !_male, onSelected: (_) => setState(() => _male = false))),
            Expanded(child: ChoiceChip(label: const Text('내국인'), selected: _korean, onSelected: (_) => setState(() => _korean = true))),
            Expanded(child: ChoiceChip(label: const Text('외국인'), selected: !_korean, onSelected: (_) => setState(() => _korean = false))),
          ]),
          const SizedBox(height: 12),
          _field(_phone, '휴대전화번호'),
          const SizedBox(height: 14),
          const ListTile(leading: Icon(Icons.check_circle_outline), title: Text('[필수] 인증 약관 전체동의')),
          const SizedBox(height: 14),
          SizedBox(height: 56, child: ElevatedButton(onPressed: _save, child: const Text('인증요청'))),
        ],
      ),
    );
  }

  Widget _field(TextEditingController c, String label, {bool obscure = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(controller: c, obscureText: obscure, decoration: InputDecoration(labelText: label, border: const OutlineInputBorder())),
    );
  }
}
