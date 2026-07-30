import 'package:flutter/material.dart';
import '../main.dart';
import '../services/storage_service.dart';
import 'profile_screen.dart';

/// 설정 화면입니다. 다크모드는 실시간 적용됩니다.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _notifications = true;
  bool _dark = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _notifications = await StorageService.getBool('notifications_enabled') ?? true;
    _dark = await StorageService.getBool('dark_mode') ?? false;
    if (mounted) setState(() {});
  }

  Future<void> _logout() async {
    await StorageService.saveBool('is_logged_in', false);
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('설정')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          _card([
            SwitchListTile(title: const Text('알림 설정'), subtitle: const Text('할 일 알림을 켜고 끌 수 있어요'), value: _notifications, onChanged: (v) async { await StorageService.saveBool('notifications_enabled', v); setState(() => _notifications = v); }),
            const Divider(height: 1),
            SwitchListTile(title: const Text('다크모드'), subtitle: const Text('화면을 어둡게 바꿔요'), value: _dark, onChanged: (v) async { await AppThemeController.setDarkMode(v); setState(() => _dark = v); }),
          ]),
          const SizedBox(height: 24),
          _card([
            ListTile(leading: const Icon(Icons.person), title: const Text('프로필'), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen()))),
            const Divider(height: 1),
            const ListTile(leading: Icon(Icons.menu_book), title: Text('앱 사용 설명서')),
            const Divider(height: 1),
            const ListTile(leading: Icon(Icons.info_outline), title: Text('앱 정보'), subtitle: Text('버전 1.0.0')),
            const Divider(height: 1),
            ListTile(leading: const Icon(Icons.logout), title: const Text('로그아웃'), onTap: _logout),
            const Divider(height: 1),
            const ListTile(leading: Icon(Icons.person_remove, color: Colors.redAccent), title: Text('회원탈퇴', style: TextStyle(color: Colors.redAccent))),
          ]),
        ],
      ),
    );
  }

  Widget _card(List<Widget> children) => Container(
    decoration: BoxDecoration(color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF1E1E1E) : Colors.white, borderRadius: BorderRadius.circular(24)),
    child: Column(children: children),
  );
}
