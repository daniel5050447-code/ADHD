import 'package:flutter/material.dart';
import 'screens/login_screen.dart';
import 'screens/main_shell.dart';
import 'services/storage_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';

/// 앱 전체 다크모드 실시간 제어용 컨트롤러입니다.
class AppThemeController {
  static final ValueNotifier<bool> isDarkMode = ValueNotifier<bool>(false);

  static Future<void> load() async {
    isDarkMode.value = await StorageService.getBool('dark_mode') ?? false;
  }

  static Future<void> setDarkMode(bool value) async {
    await StorageService.saveBool('dark_mode', value);
    isDarkMode.value = value;
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 🚨 파이어베이스 초기화 코드 추가
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    print("🔥 파이어베이스 초기화 성공!");
  } catch (e) {
    print("❌ 파이어베이스 초기화 실패: $e");
  }

  await AppThemeController.load();
  runApp(const FocusApp());
}

class FocusApp extends StatefulWidget {
  const FocusApp({super.key});

  @override
  State<FocusApp> createState() => _FocusAppState();
}

class _FocusAppState extends State<FocusApp> {
  bool _loggedIn = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _loadLogin();
  }

  Future<void> _loadLogin() async {
    final saved = await StorageService.getBool('is_logged_in') ?? false;
    if (!mounted) return;
    setState(() {
      _loggedIn = saved;
      _loaded = true;
    });
  }

  Future<void> _setLogin(bool value) async {
    await StorageService.saveBool('is_logged_in', value);
    if (!mounted) return;
    setState(() => _loggedIn = value);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const MaterialApp(
          home: Scaffold(body: Center(child: CircularProgressIndicator())));
    }

    return ValueListenableBuilder<bool>(
      valueListenable: AppThemeController.isDarkMode,
      builder: (context, dark, _) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: '집중합시다',
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF8B7CF6),
              surface: const Color(0xFFFFF8F2),
            ),
            scaffoldBackgroundColor: const Color(0xFFFFF8F2),
            cardTheme: CardThemeData(
              color: const Color(0xFFFFFDF9),
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
              shadowColor: const Color(0x18A78BFA),
            ),
            appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xFFFFF8F2),
              elevation: 0,
              scrolledUnderElevation: 0,
              foregroundColor: Color(0xFF2D2A24),
              titleTextStyle: TextStyle(
                fontSize: 20, fontWeight: FontWeight.bold,
                color: Color(0xFF2D2A24), letterSpacing: -0.3,
              ),
            ),
            elevatedButtonTheme: ElevatedButtonThemeData(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF8B7CF6),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                textStyle: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: 0.2),
              ),
            ),
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: Color(0xFFE0D8F4)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: Color(0xFFE0D8F4)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: Color(0xFF8B7CF6), width: 2),
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            ),
            textTheme: const TextTheme(
              bodyMedium: TextStyle(color: Color(0xFF2D2A24), height: 1.6, letterSpacing: 0.1),
              bodySmall: TextStyle(color: Color(0xFF8A8078), height: 1.5),
            ),
            snackBarTheme: SnackBarThemeData(
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              backgroundColor: const Color(0xFF2D2A24),
            ),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF8B7CF6),
              brightness: Brightness.dark,
              surface: const Color(0xFF1C1917),
            ),
            scaffoldBackgroundColor: const Color(0xFF1C1917),
            cardTheme: CardThemeData(
              color: const Color(0xFF2C2824),
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            ),
            appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xFF1C1917),
              elevation: 0,
              scrolledUnderElevation: 0,
            ),
            elevatedButtonTheme: ElevatedButtonThemeData(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF8B7CF6),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
              ),
            ),
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: const Color(0xFF2C2824),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: Color(0xFF3D3832)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: Color(0xFF3D3832)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: Color(0xFF8B7CF6), width: 2),
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            ),
            snackBarTheme: SnackBarThemeData(
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
          home: _loggedIn
              ? MainShell(onLogout: () => _setLogin(false))
              : LoginScreen(onLogin: () => _setLogin(true)),
        );
      },
    );
  }
}
