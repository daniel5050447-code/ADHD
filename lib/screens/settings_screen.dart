import 'package:flutter/material.dart';
import '../main.dart';
import '../models/screening.dart';
import '../services/notification_service.dart';
import '../services/screening_service.dart';
import '../services/storage_service.dart';
import 'profile_screen.dart';
import 'screening_result_screen.dart';
import 'screening_screen.dart';

/// 설정 화면입니다. 다크모드는 실시간 적용됩니다.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _notifications = true;
  bool _dark = false;
  bool _autoScheduleOnAdd = true;
  String? _userId;
  UserPrefs? _prefs;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _notifications = await StorageService.getBool('notifications_enabled') ?? true;
    _dark = await StorageService.getBool('dark_mode') ?? false;
    _autoScheduleOnAdd = await StorageService.getBool('auto_schedule_on_add') ?? true;
    _userId = await currentUserId();
    try {
      _prefs = await ScreeningService.loadPrefs(_userId!);
    } catch (_) {
      _prefs = const UserPrefs();
    }
    if (mounted) setState(() {});
  }

  Future<void> _updatePrefs(UserPrefs p) async {
    setState(() => _prefs = p);
    await ScreeningService.savePrefs(_userId!, p);
  }

  Future<void> _open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (_userId != null) {
      final p = await ScreeningService.loadPrefs(_userId!); // 다시 검사하면 설정이 바뀌므로 새로 읽는다
      if (mounted) setState(() => _prefs = p);
    }
  }

  Widget _choice<T>(String title, String subtitle, T value, Map<T, String> options, ValueChanged<T> onChanged) =>
      ListTile(
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: DropdownButton<T>(
          value: value,
          underline: const SizedBox.shrink(),
          items: [for (final e in options.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      );

  List<Widget> _personalSection() {
    final p = _prefs;
    if (p == null || _userId == null) return const [];
    final uid = _userId!;
    return [
      const Padding(
        padding: EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Text('나에게 맞춘 설정', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      _card([
        ListTile(
          leading: const Icon(Icons.hexagon_outlined),
          title: const Text('내 검사 결과 보기'),
          subtitle: const Text('영역별 그래프와 자세한 설명'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _open(ScreeningResultScreen(userId: uid)),
        ),
        const Divider(height: 1),
        _choice<int>('할 일 쪼개는 단위', '세분화할 때 먼저 추천하는 시간', p.unitMinutes,
            {for (final m in [5, 10, 15, 20, 30]) m: '$m분'}, (v) => _updatePrefs(p.copyWith(unitMinutes: v))),
        const Divider(height: 1),
        _choice<int>('쉬는 시간 간격', '오늘 일정 자동 배치 때', p.breakEveryMin,
            {for (final m in [45, 60, 90]) m: '$m분마다'}, (v) => _updatePrefs(p.copyWith(breakEveryMin: v))),
        const Divider(height: 1),
        _choice<String>('핑이 말투', '채팅 답변 길이', p.replyStyle, replyStyleLabels,
            (v) => _updatePrefs(p.copyWith(replyStyle: v))),
        const Divider(height: 1),
        _choice<String>('계약서 검사 바로가기', '홈 화면에 표시', p.contractShortcut, contractShortcutLabels,
            (v) => _updatePrefs(p.copyWith(contractShortcut: v))),
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.refresh),
          title: const Text('다시 검사하기'),
          subtitle: const Text('검사 결과에 맞춰 위 설정이 다시 정해져요'),
          onTap: () => _open(ScreeningScreen(userId: uid)),
        ),
      ]),
      const SizedBox(height: 24),
    ];
  }

  Future<void> _logout() async {
    // 설정 화면을 먼저 닫아야, 첫 화면이 로그인 화면으로 바뀔 때 설정 화면이 위에 남지 않는다.
    Navigator.of(context).popUntil((r) => r.isFirst);
    await AppAuthController.setLoggedIn(false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('설정')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          _card([
            SwitchListTile(title: const Text('알림 설정'), subtitle: const Text('시각을 정한 할 일, 아침 9시 오늘 할 일, 집중 타이머 종료를 알려줘요'), value: _notifications, onChanged: (v) async { await NotificationService.setEnabled(v); setState(() => _notifications = v); }),
            const Divider(height: 1),
            SwitchListTile(title: const Text('다크모드'), subtitle: const Text('화면을 어둡게 바꿔요'), value: _dark, onChanged: (v) async { await AppThemeController.setDarkMode(v); setState(() => _dark = v); }),
            const Divider(height: 1),
            SwitchListTile(
              title: const Text('새 할 일 자동 배치'),
              subtitle: const Text('오늘 할 일을 추가하면 자동으로 순서 배치를 제안해요 (목표 시간이 있으면 세분화도)'),
              value: _autoScheduleOnAdd,
              onChanged: (v) async {
                await StorageService.saveBool('auto_schedule_on_add', v);
                setState(() => _autoScheduleOnAdd = v);
              },
            ),
          ]),
          const SizedBox(height: 24),
          ..._personalSection(),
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
