import 'package:flutter/material.dart';

class PetCharacter {
  final String name;
  int level;
  int currentExp;
  int maxExp;
  final int maxExpStep;
  final Color gaugeColor;
  final List<String> idleImages;
  final List<String> clickImages;

  PetCharacter({
    required this.name,
    this.level = 1,
    this.currentExp = 0,
    this.maxExp = 1000,
    this.maxExpStep = 1000,
    required this.gaugeColor,
    required this.idleImages,
    required this.clickImages,
  });

  int get clearBonusExp {
    if (level == 1) return 500;
    if (level == 2) return 600;
    if (level == 3) return 800;
    if (level == 4) return 900;
    return 1000;
  }

  String get currentIdleImage {
    final idx = (level - 1).clamp(0, idleImages.length - 1);
    return idleImages[idx];
  }

  String get currentClickImage {
    final idx = (level - 1).clamp(0, clickImages.length - 1);
    return clickImages[idx];
  }
}

class TodoItem {
  String? firestoreId;
  String text;
  bool done;
  bool active;

  TodoItem({
    this.firestoreId,
    required this.text,
    this.done = false,
    this.active = false,
  });
}

class PopupData {
  final String text;
  final Color color;
  int framesLeft;
  final bool isSmall;
  final double? customY;

  PopupData({
    required this.text,
    required this.color,
    required int durationFrames,
    this.isSmall = false,
    this.customY,
  }) : framesLeft = durationFrames;
}

class FloatingTextData {
  final String text;
  final Color color;
  final double startX;
  double y;
  int framesLeft;
  final int maxFrames;

  FloatingTextData({
    required this.text,
    required this.startX,
    required double startY,
    required this.color,
    required int durationFrames,
  })  : y = startY,
        framesLeft = durationFrames,
        maxFrames = durationFrames;
}

class GameState {
  final PetCharacter mainChar;
  final PetCharacter duckChar;
  final PetCharacter rabbitChar;
  final PetCharacter catChar;
  bool isMusicOn;
  int starvingFrames;

  GameState({
    required this.mainChar,
    required this.duckChar,
    required this.rabbitChar,
    required this.catChar,
    this.isMusicOn = false,
    this.starvingFrames = 0,
  });

  factory GameState.initial() => GameState(
        mainChar: PetCharacter(
          name: '밥돌이',
          gaugeColor: const Color(0xFF2ECC71),
          idleImages: [
            'assets/images/testim.png',
            'assets/images/testim2.png',
            'assets/images/testim3.png',
            'assets/images/testim4.png',
          ],
          clickImages: [
            'assets/images/testimg.png',
            'assets/images/testimg2.png',
            'assets/images/testimg3.png',
            'assets/images/testimg4.png',
          ],
        ),
        duckChar: PetCharacter(
          name: '오리',
          gaugeColor: const Color(0xFFF1C40F),
          idleImages: [
            'assets/images/wduck.png',
            'assets/images/wduck1.png',
            'assets/images/wduck2.png',
            'assets/images/wduck3.png',
            'assets/images/wduck4.png',
          ],
          clickImages: [
            'assets/images/wducks.png',
            'assets/images/wduck1s.png',
            'assets/images/wduck2s.png',
            'assets/images/wduck3s.png',
            'assets/images/wduck3s.png', // wduck4s 없으므로 fallback
          ],
        ),
        rabbitChar: PetCharacter(
          name: '토끼',
          gaugeColor: const Color(0xFF9B59B6),
          idleImages: ['assets/images/rbi.png'],
          clickImages: ['assets/images/rbis.png'],
        ),
        catChar: PetCharacter(
          name: '고양이',
          gaugeColor: const Color(0xFFFE8EA4),
          idleImages: [
            'assets/images/ctest.png',
            'assets/images/ctest2.png',
            'assets/images/ctest3.png',
          ],
          clickImages: [
            'assets/images/ctests.png',
            'assets/images/ctests2.png',
            'assets/images/ctests3.png',
          ],
        ),
      );
}

// 여러 날을 비웠어도 페널티는 한 번 — 돌아온 사용자를 한꺼번에 깎지 않으려고.
bool missedDailyGoal({
  required String lastCheckDate,
  required String today,
  String? lastDoneDate,
}) {
  final skippedDays =
      DateTime.parse(today).difference(DateTime.parse(lastCheckDate)).inDays > 1;
  return lastDoneDate != lastCheckDate || skippedDays;
}
