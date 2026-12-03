import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../services/notification_service.dart';
import '../services/screening_service.dart';
import 'home_screen.dart';
import 'screening_screen.dart';
import 'square_pet_game_screen.dart';
import 'todo_screen.dart';
import 'ai_screen.dart';

/// MainShell의 탭을 바깥에서 전환하기 위한 컨트롤러입니다 (AppThemeController와 같은 패턴).
///
/// 홈 화면 등 IndexedStack 안의 다른 탭에서 "할 일로 이동" 같은 버튼을 누를 때,
/// Navigator.push로 새 화면을 쌓으면 MainShell 바깥의 별도 라우트가 되어 하단 탭
/// 내비게이션 바가 사라진다. 대신 이미 떠 있는 MainShell의 탭 인덱스만 바꾼다.
class MainShellController {
  static final ValueNotifier<int> tabIndex = ValueNotifier<int>(0);

  static void switchTab(int index) => tabIndex.value = index;
}

class MainShell extends StatefulWidget {
  final VoidCallback onLogout;
  const MainShell({super.key, required this.onLogout});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  static const _pages = [
    HomeScreen(),
    TodoScreen(),
    AiScreen(),
    SquarePetGameScreen(),
  ];

  // 할 일은 할 일 화면·채팅·자동 배치 등 여러 곳에서 바뀌므로, 로그인한 동안
  // 여기 한 곳에서 지켜보며 알림을 다시 맞춘다.
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _tasksSub;

  @override
  void initState() {
    super.initState();
    _startNotificationSync();
    _askScreeningIfFirstTime();
  }

  // 계정마다 처음 한 번: 검사 기록(건너뛰기 포함)이 없으면 맞춤 설정 검사를 띄운다.
  Future<void> _askScreeningIfFirstTime() async {
    final userId = await currentUserId();
    bool done;
    try {
      done = await ScreeningService.hasResult(userId);
    } catch (_) {
      return; // 오프라인 등으로 확인 못 하면 다음 실행 때 다시 묻는다
    }
    if (done || !mounted) return;
    Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => ScreeningScreen(userId: userId, onboarding: true),
    ));
  }

  Future<void> _startNotificationSync() async {
    final userId = await currentUserId();
    if (!mounted) return;
    NotificationService.startFor(userId);
    if (await NotificationService.isEnabled()) {
      await NotificationService.requestPermission();
    }
    _tasksSub = FirebaseFirestore.instance
        .collection('users')
        .doc(userId)
        .collection('tasks')
        .snapshots()
        .listen((s) => NotificationService.syncTasks(userId, s.docs));
  }

  @override
  void dispose() {
    _tasksSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;

    return ValueListenableBuilder<int>(
      valueListenable: MainShellController.tabIndex,
      builder: (context, index, _) {
        return Scaffold(
          body: IndexedStack(index: index, children: _pages),
          bottomNavigationBar: SafeArea(
            child: Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              decoration: BoxDecoration(
                color: dark ? const Color(0xFF1C1C1E) : Colors.white,
                borderRadius: BorderRadius.circular(28),
                boxShadow: [
                  BoxShadow(
                    color: dark
                        ? Colors.black.withOpacity(0.4)
                        : Colors.black.withOpacity(0.08),
                    blurRadius: 24,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: NavigationBar(
                height: 68,
                selectedIndex: index,
                backgroundColor: Colors.transparent,
                indicatorColor: const Color(0xFFEDE9FF),
                labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                onDestinationSelected: MainShellController.switchTab,
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home, color: Color(0xFF8B7CF6)),
                    label: '홈',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.checklist_outlined),
                    selectedIcon: Icon(Icons.checklist, color: Color(0xFF8B7CF6)),
                    label: '할 일',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.chat_bubble_outline),
                    selectedIcon: Icon(Icons.chat_bubble, color: Color(0xFF8B7CF6)),
                    label: 'AI',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.sports_esports_outlined),
                    selectedIcon: Icon(Icons.sports_esports, color: Color(0xFF8B7CF6)),
                    label: '게임',
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
