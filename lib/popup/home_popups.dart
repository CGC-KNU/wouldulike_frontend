import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:new1/services/popup_service.dart';
import 'package:new1/utils/url_launcher_util.dart';

/// 서버가 내려준 팝업을 띄우고, 사용자가 그만 보기로 한 것을 기억한다.
/// 이벤트 탭(모든 팝업)과 지도 홈(약관 안내만, [PolicyNoticeFlow])이 같이 쓴다.
class HomePopups {
  const HomePopups._();

  static const String _dismissedPrefix = 'home_popup_dismissed';
  static const String _noticeClosedPrefix = 'home_notice_closed';

  static String _todayKey(int id) {
    final now = DateTime.now();
    final month = now.month.toString().padLeft(2, '0');
    final day = now.day.toString().padLeft(2, '0');
    return '$_dismissedPrefix:$id:${now.year}-$month-$day';
  }

  /// 오늘 그만 보기로 했거나, 이미 한 번 닫은 약관 안내.
  static bool isHidden(SharedPreferences prefs, HomePopupItem item) =>
      (prefs.getBool(_todayKey(item.id)) ?? false) ||
      (prefs.getBool('$_noticeClosedPrefix:${item.id}') ?? false);

  static Future<Map<int, Uint8List?>> loadImages(
    List<HomePopupItem> popups,
  ) async {
    final results = <int, Uint8List?>{};
    await Future.wait(
      popups.map((popup) async {
        results[popup.id] = await _fetchImage(popup.imageUrl);
      }),
    );
    return results;
  }

  static Future<Uint8List?> _fetchImage(String imageUrl) async {
    final uri = Uri.tryParse(imageUrl);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      return null;
    }
    try {
      final response = await http.get(uri);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response.bodyBytes;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> show(
    BuildContext context,
    List<HomePopupItem> popups,
    Map<int, Uint8List?> images, {
    required SharedPreferences prefs,
  }) async {
    // 여러 장이면 넘겨서 본 것만 기록한다 (첫 장은 항상 보인다).
    final viewed = <HomePopupItem>{popups.first};
    await showGeneralDialog<void>(
      context: context,
      barrierLabel: 'popup',
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.62),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        void close() {
          if (dialogContext.mounted) Navigator.of(dialogContext).pop();
        }

        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Material(
              color: Colors.transparent,
              child: _HomePopupCarouselDialog(
                popups: popups,
                preloadedImages: images,
                onViewed: viewed.add,
                onTapPopup: (popup) async {
                  close();
                  if (popup.hasLink && context.mounted) {
                    await _openLink(context, popup.instagramUrl);
                  }
                },
                onDismissToday: (popup) async {
                  await prefs.setBool(_todayKey(popup.id), true);
                  close();
                },
                onClose: close,
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curve =
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curve,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.95, end: 1.0).animate(curve),
            child: child,
          ),
        );
      },
    );
    // 닫기·눌러서 이동·뒤로 가기 모두 여기로 온다. 약관 안내는 다시 띄우지 않는다.
    // 그림을 못 받아 내용을 못 본 것은 남기지 않는다.
    for (final popup in viewed) {
      if (popup.isPolicyNotice && images[popup.id] != null) {
        await prefs.setBool('$_noticeClosedPrefix:${popup.id}', true);
      }
    }
  }

  static Future<void> _openLink(BuildContext context, String url) async {
    try {
      await UrlLauncherUtil.launchURL(url);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('페이지를 열지 못했어요. 잠시 후 다시 시도해 주세요.')),
      );
    }
  }
}

/// 앱을 켜면 지도 홈에서 약관·처리방침 안내를 한 번 띄운다.
/// 홍보 팝업은 예전처럼 이벤트 탭에서만 뜬다.
class PolicyNoticeFlow {
  const PolicyNoticeFlow._();

  static const Duration _recheckAfter = Duration(hours: 1);
  static const Duration _loadTimeout = Duration(seconds: 5);
  static DateTime? _checkedAt;
  static bool _running = false;

  @visibleForTesting
  static void reset() {
    _checkedAt = null;
    _running = false;
  }

  /// 띄웠으면(또는 이미 떠 있으면) true — 다른 안내 창을 겹쳐 띄우지 않게.
  /// [canShow] 는 불러오는 동안 화면이 바뀌었는지 띄우기 직전에 다시 확인한다.
  static Future<bool> maybePresent(
    BuildContext context, {
    required bool Function() canShow,
  }) async {
    if (_running) return true;
    final last = _checkedAt;
    if (last != null && DateTime.now().difference(last) < _recheckAfter) {
      return false;
    }
    _running = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final (notices, images) = await _load(prefs).timeout(_loadTimeout);
      if (!context.mounted || !canShow()) return false;
      _checkedAt = DateTime.now();
      if (notices.isEmpty) return false;
      await HomePopups.show(context, notices, images, prefs: prefs);
      return true;
    } catch (_) {
      // 못 불러오면 다음에 앱을 열 때 다시 시도한다.
      return false;
    } finally {
      _running = false;
    }
  }

  static Future<(List<HomePopupItem>, Map<int, Uint8List?>)> _load(
    SharedPreferences prefs,
  ) async {
    final notices = (await PopupService.fetchVisiblePopups())
        .where((item) => item.isPolicyNotice)
        .where((item) => !HomePopups.isHidden(prefs, item))
        .toList(growable: false);
    final images = await HomePopups.loadImages(notices);
    if (notices.any((item) => images[item.id] == null)) {
      throw StateError('notice image unavailable');
    }
    return (notices, images);
  }
}

class _HomePopupCarouselDialog extends StatefulWidget {
  const _HomePopupCarouselDialog({
    required this.popups,
    required this.preloadedImages,
    required this.onViewed,
    required this.onTapPopup,
    required this.onDismissToday,
    required this.onClose,
  });

  final List<HomePopupItem> popups;
  final Map<int, Uint8List?> preloadedImages;
  final void Function(HomePopupItem popup) onViewed;
  final Future<void> Function(HomePopupItem popup) onTapPopup;
  final Future<void> Function(HomePopupItem popup) onDismissToday;
  final VoidCallback onClose;

  @override
  State<_HomePopupCarouselDialog> createState() =>
      _HomePopupCarouselDialogState();
}

class _HomePopupCarouselDialogState extends State<_HomePopupCarouselDialog> {
  late final PageController _controller;
  Timer? _autoSlideTimer;
  int _currentIndex = 0;
  static const Duration _autoSlideDuration = Duration(seconds: 3);

  @override
  void initState() {
    super.initState();
    _controller = PageController();
    _startAutoSlide();
  }

  @override
  void dispose() {
    _stopAutoSlide();
    _controller.dispose();
    super.dispose();
  }

  void _startAutoSlide() {
    _autoSlideTimer?.cancel();
    if (widget.popups.length <= 1) return;

    _autoSlideTimer = Timer.periodic(_autoSlideDuration, (timer) {
      if (!mounted || !_controller.hasClients) {
        timer.cancel();
        return;
      }

      final itemCount = widget.popups.length;
      if (itemCount <= 1) return;

      final nextPage = (_currentIndex + 1) % itemCount;
      _controller.animateToPage(
        nextPage,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
    });
  }

  void _stopAutoSlide() {
    _autoSlideTimer?.cancel();
    _autoSlideTimer = null;
  }

  @override
  Widget build(BuildContext context) {
    final currentPopup = widget.popups[_currentIndex];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 310,
            child: AspectRatio(
              // 에셋 규격 1080×1250 px (1 : 1.157) 기준
              aspectRatio: 1 / 1.157,
              child: PageView.builder(
                controller: _controller,
                itemCount: widget.popups.length,
                physics: widget.popups.length > 1
                    ? const PageScrollPhysics()
                    : const NeverScrollableScrollPhysics(),
                onPageChanged: (index) {
                  if (_currentIndex != index) {
                    widget.onViewed(widget.popups[index]);
                    setState(() {
                      _currentIndex = index;
                    });
                    _startAutoSlide();
                  }
                },
                itemBuilder: (context, index) {
                  final popup = widget.popups[index];
                  return GestureDetector(
                    onTap: () => widget.onTapPopup(popup),
                    child: Container(
                      color: const Color(0xFF111827),
                      child: _PopupImageView(
                        imageBytes: widget.preloadedImages[popup.id],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        if (widget.popups.length > 1) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(widget.popups.length, (index) {
              final active = index == _currentIndex;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: active ? 10 : 6,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: active ? Colors.white : Colors.white38,
                  borderRadius: BorderRadius.circular(99),
                ),
              );
            }),
          ),
        ],
        const SizedBox(height: 10),
        SizedBox(
          width: 310,
          child: Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => widget.onDismissToday(currentPopup),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Text(
                    currentPopup.isPolicyNotice ? '다시 보지 않기' : '오늘 그만 보기',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              Container(width: 1, height: 18, color: Colors.white38),
              Expanded(
                child: TextButton(
                  onPressed: widget.onClose,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text(
                    '닫기',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PopupImageView extends StatelessWidget {
  const _PopupImageView({required this.imageBytes});

  final Uint8List? imageBytes;

  @override
  Widget build(BuildContext context) {
    if (imageBytes == null || imageBytes!.isEmpty) {
      return const Center(
        child: Icon(
          Icons.broken_image_outlined,
          color: Colors.white70,
        ),
      );
    }
    return Image.memory(
      imageBytes!,
      fit: BoxFit.cover,
      gaplessPlayback: true,
    );
  }
}
