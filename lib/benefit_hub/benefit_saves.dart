import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub_benefit.dart';

/// 저장한 혜택 하나 — 저장할 때의 내용([HubBenefit.raw])과 저장한 때.
class SavedBenefit {
  const SavedBenefit({required this.benefit, required this.savedAt});

  final HubBenefit benefit;
  final DateTime savedAt;

  String get id => benefit.id;

  Map<String, dynamic> toJson() => {
        'id': benefit.id,
        'saved_at': savedAt.toUtc().toIso8601String(),
        'item': benefit.raw,
      };

  static SavedBenefit? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final b = HubBenefit.tryParse(raw['item']);
    final at = DateTime.tryParse('${raw['saved_at'] ?? ''}');
    if (b == null || at == null) return null;
    return SavedBenefit(benefit: b, savedAt: at.toLocal());
  }
}

/// 다모아 하트로 저장한 혜택(목업 다모아_저장_목업_1223, 안 C — 1223 민찬).
///
/// **기기에만 둔다**(찜한 식당과 같다, 1223 결정). 앱을 지우거나 폰을 바꾸면 사라진다.
/// 허브는 끝난 혜택을 목록에서 빼므로, 저장할 때 내용을 통째로 남겨 「끝났어요」로 보여 준다.
/// 끝난 것은 사용자가 「끝난 혜택 지우기」로 지울 때까지 둔다.
class BenefitSaves extends ChangeNotifier {
  BenefitSaves._();

  static final BenefitSaves instance = BenefitSaves._();

  static const _key = 'benefit_saved_v1';

  final List<SavedBenefit> _items = [];
  Future<void>? _loading;
  bool _loaded = false;

  bool get loaded => _loaded;

  /// 저장한 차례(먼저 저장한 것이 앞).
  List<SavedBenefit> get items => List.unmodifiable(_items);
  int get count => _items.length;
  bool contains(String id) => _items.any((e) => e.id == id);

  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final s = prefs.getString(_key);
      if (s != null) {
        final list = jsonDecode(s);
        if (list is List) {
          final seen = <String>{};
          for (final e in list) {
            final item = SavedBenefit.tryParse(e);
            if (item != null && seen.add(item.id)) _items.add(item);
          }
        }
      }
    } catch (e) {
      debugPrint('[BenefitSaves] load failed: $e');
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _write() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode([for (final e in _items) e.toJson()]));
  }

  /// 저장. 내용이 없는 항목(샘플 등 [HubBenefit.raw] 가 없는 것)은 저장하지 않고 false.
  Future<bool> add(HubBenefit b, {DateTime? now}) async {
    await ensureLoaded();
    if (b.raw == null) return false;
    if (contains(b.id)) return true;
    _items.add(SavedBenefit(benefit: b, savedAt: now ?? DateTime.now()));
    notifyListeners();
    await _write();
    return true;
  }

  /// 풀기. 되돌릴 때 쓰라고 지금 목록을 돌려준다.
  Future<List<SavedBenefit>> remove(String id) async {
    await ensureLoaded();
    final before = List<SavedBenefit>.of(_items);
    _items.removeWhere((e) => e.id == id);
    if (_items.length != before.length) {
      notifyListeners();
      await _write();
    }
    return before;
  }

  /// 「끝난 혜택 지우기」. 지운 개수와 되돌릴 목록.
  Future<(int, List<SavedBenefit>)> clearEnded(DateTime now) async {
    await ensureLoaded();
    final before = List<SavedBenefit>.of(_items);
    _items.removeWhere((e) => BenefitPeriod.of(e.benefit, now).kind == PeriodKind.closed);
    final n = before.length - _items.length;
    if (n > 0) {
      notifyListeners();
      await _write();
    }
    return (n, before);
  }

  /// 「되돌리기」 — [remove] · [clearEnded] 가 돌려준 목록으로.
  Future<void> restore(List<SavedBenefit> snapshot) async {
    _items
      ..clear()
      ..addAll(snapshot);
    notifyListeners();
    await _write();
  }

  /// 새로 받은 허브 목록에 같은 혜택이 있으면 저장본을 새 내용으로 바꾼다(문구 · 마감 수정 반영).
  Future<void> refreshFrom(BenefitHubFeed feed) async {
    if (feed.failed || feed.isSample) return;
    await ensureLoaded();
    if (_items.isEmpty) return;
    final byId = {for (final b in feed.items) b.id: b};
    var changed = false;
    for (var i = 0; i < _items.length; i++) {
      final fresh = byId[_items[i].id];
      if (fresh == null || fresh.raw == null) continue;
      if (jsonEncode(fresh.raw) == jsonEncode(_items[i].benefit.raw)) continue;
      _items[i] = SavedBenefit(benefit: fresh, savedAt: _items[i].savedAt);
      changed = true;
    }
    if (changed) {
      notifyListeners();
      await _write();
    }
  }

  @visibleForTesting
  void resetForTest() {
    _items.clear();
    _loading = null;
    _loaded = false;
  }
}

/// 저장 목록의 세 칸 — 받을 수 있어요 · 시작 전 · 끝났어요(목업 1223).
/// 칸 안은 곧 끝나는 순(마감 없는 것은 뒤), 같으면 최근에 저장한 것이 앞.
class SavedSections {
  const SavedSections({required this.now, required this.upcoming, required this.ended});

  final List<SavedBenefit> now;
  final List<SavedBenefit> upcoming;
  final List<SavedBenefit> ended;

  bool get isEmpty => now.isEmpty && upcoming.isEmpty && ended.isEmpty;

  static SavedSections of(List<SavedBenefit> items, DateTime today) {
    int left(SavedBenefit e) => e.benefit.daysLeftOn(today) ?? 1 << 30;
    int byDue(SavedBenefit a, SavedBenefit b) {
      final c = left(a).compareTo(left(b));
      return c != 0 ? c : b.savedAt.compareTo(a.savedAt);
    }

    final now = <SavedBenefit>[], up = <SavedBenefit>[], end = <SavedBenefit>[];
    for (final e in items) {
      switch (BenefitPeriod.of(e.benefit, today).kind) {
        case PeriodKind.closed:
          end.add(e);
        case PeriodKind.upcoming:
          up.add(e);
        default:
          now.add(e);
      }
    }
    now.sort(byDue);
    up.sort((a, b) {
      final c = a.benefit.applyFrom!.compareTo(b.benefit.applyFrom!);
      return c != 0 ? c : byDue(a, b);
    });
    end.sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return SavedSections(now: now, upcoming: up, ended: end);
  }
}
