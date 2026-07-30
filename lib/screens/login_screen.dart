import 'package:flutter/material.dart';
import '../services/storage_service.dart';
import 'signup_screen.dart';

class LoginScreen extends StatefulWidget {
  final VoidCallback onLogin;
  const LoginScreen({super.key, required this.onLogin});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _id = TextEditingController();
  final _pw = TextEditingController();

  Future<void> _login() async {
    await StorageService.saveString('user_login_id', _id.text.trim());
    await StorageService.saveBool('is_logged_in', true);
    widget.onLogin();
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          // 상단 그라디언트 배경
          Container(
            height: h * 0.46,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF6C63FF), Color(0xFF8B7CF6), Color(0xFFC084FC)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                // 로고 영역
                SizedBox(
                  height: h * 0.38,
                  child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('🐣', style: TextStyle(fontSize: 72)),
                      SizedBox(height: 14),
                      Text(
                        '집중합시다',
                        style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          letterSpacing: -0.5,
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        'ADHD 코치 핑이와 함께해요',
                        style: TextStyle(fontSize: 14, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
                // 폼 카드 (위로 올라오는 느낌)
                Expanded(
                  child: Container(
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.vertical(top: Radius.circular(36)),
                      boxShadow: [
                        BoxShadow(color: Color(0x228B7CF6), blurRadius: 30, offset: Offset(0, -6)),
                      ],
                    ),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(28, 32, 28, 24),
                      children: [
                        const Text(
                          '로그인',
                          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, letterSpacing: -0.5),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          '다시 만나서 반가워요 👋',
                          style: TextStyle(fontSize: 14, color: Color(0xFF8A8A8E)),
                        ),
                        const SizedBox(height: 28),
                        _Field(controller: _id, label: '아이디', icon: Icons.person_outline),
                        const SizedBox(height: 14),
                        _Field(controller: _pw, label: '비밀번호', icon: Icons.lock_outline, obscure: true),
                        const SizedBox(height: 28),
                        _GradBtn(onTap: _login, label: '로그인'),
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _link('아이디 찾기', () {}),
                            const _dot(),
                            _link('비밀번호 찾기', () {}),
                            const _dot(),
                            _link(
                              '회원가입',
                              () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SignupScreen())),
                              bold: true,
                            ),
                          ],
                        ),
                      ],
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

  Widget _link(String t, VoidCallback fn, {bool bold = false}) => TextButton(
        onPressed: fn,
        style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
        child: Text(
          t,
          style: TextStyle(
            color: bold ? const Color(0xFF8B7CF6) : const Color(0xFF8A8A8E),
            fontWeight: bold ? FontWeight.bold : FontWeight.normal,
            fontSize: 13,
          ),
        ),
      );
}

class _dot extends StatelessWidget {
  const _dot();
  @override
  Widget build(BuildContext context) =>
      const Text('·', style: TextStyle(color: Color(0xFFD0D0D0)));
}

class _Field extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool obscure;
  const _Field({required this.controller, required this.label, required this.icon, this.obscure = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF5F5F7),
        borderRadius: BorderRadius.circular(16),
      ),
      child: TextField(
        controller: controller,
        obscureText: obscure,
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(color: Color(0xFF8A8A8E), fontSize: 14),
          prefixIcon: Icon(icon, color: const Color(0xFF8B7CF6), size: 22),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        ),
      ),
    );
  }
}

class _GradBtn extends StatelessWidget {
  final VoidCallback onTap;
  final String label;
  const _GradBtn({required this.onTap, required this.label});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 58,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF6C63FF), Color(0xFF8B7CF6)],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF8B7CF6).withOpacity(0.45),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Text(
          label,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16, letterSpacing: 0.3),
        ),
      ),
    );
  }
}
