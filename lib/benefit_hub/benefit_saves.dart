import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub_benefit.dart';

/// 찜한 혜택 하나 — 저장할 때의 내용([HubBenefit.raw])과 저장한 때.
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

/// 다모아 하트로 찜한 혜택(목업 다모아_찜_1227).
///
/// **기기에만 둔다**(찜한 식당과 같다, 1223 결정). 앱을 지우거나 폰을 바꾸면 사라진다.
/// 허브 목록에서 빠져도 다시 그리려고 찜할 때 내용을 통째로 남긴다.
/// 기한이 지난 찜은 마감 다음 날 0시부터 저절로 지운다(1227 결정, 휴대폰의 오늘 기준). 마감일이 없으면 남는다.
class BenefitSaves extends ChangeNotifier {
  BenefitSaves._();

  static final BenefitSaves instance = BenefitSaves._();

  static const _key = 'benefit_saved_v1';

  final List<SavedBenefit> _items = [];
  Future<void>? _loading;
  bool _loaded = false;

  bool get loaded => _loaded;

  /// 오늘. 테스트에서 고정한다.
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  static bool _over(SavedBenefit e, DateTime now) =>
      BenefitPeriod.of(e.benefit, now).kind == PeriodKind.closed;

  /// 찜한 차례(먼저 찜한 것이 앞).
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
    final n = _items.length;
    _items.removeWhere((e) => _over(e, clock()));
    notifyListeners();
    if (_items.length != n) await _write();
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

  /// 기한이 지난 찜을 지운다. 불러올 때 한 번 하고, 켜 둔 채 날이 바뀔 수 있어 찜 화면을 열 때도 한다.
  Future<void> dropEnded(DateTime now) async {
    await ensureLoaded();
    final n = _items.length;
    _items.removeWhere((e) => _over(e, now));
    if (_items.length == n) return;
    notifyListeners();
    await _write();
  }

  /// 「되돌리기」 — [remove] 가 돌려준 목록으로.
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
    clock = DateTime.now;
  }
}

/// 찜한 혜택의 세 칸(1227 결정). 허브 혜택의 38% 는 마감일이 없어 마감순만으로는 못 세운다.
///   - 곧 끝나요: 오늘 ~ 3일 안, 마감 가까운 순
///   - 받을 수 있어요: 나머지(마감일 없는 것 포함), 나중에 찜한 순
///   - 시작 전: 시작 가까운 순
/// 기한이 지난 것은 어디에도 없다.
class SavedSections {
  const SavedSections({required this.soon, required this.now, required this.upcoming});

  static const int soonDays = 3;

  final List<SavedBenefit> soon;
  final List<SavedBenefit> now;
  final List<SavedBenefit> upcoming;

  bool get isEmpty => soon.isEmpty && now.isEmpty && upcoming.isEmpty;

  static SavedSections of(List<SavedBenefit> items, DateTime today) {
    // 같은 값이면 나중에 찜한 것이 앞. 같은 때 찜했으면 뒤에 담긴 것이 앞.
    final latest = [for (final (i, e) in items.indexed) (i, e)]..sort((a, b) {
        final c = b.$2.savedAt.compareTo(a.$2.savedAt);
        return c != 0 ? c : b.$1.compareTo(a.$1);
      });
    final soon = <SavedBenefit>[], now = <SavedBenefit>[], up = <SavedBenefit>[];
    for (final (_, e) in latest) {
      switch (BenefitPeriod.of(e.benefit, today).kind) {
        case PeriodKind.closed:
          break;
        case PeriodKind.upcoming:
          up.add(e);
        default:
          final left = e.benefit.always ? null : e.benefit.daysLeftOn(today);
          (left != null && left <= soonDays ? soon : now).add(e);
      }
    }
    _stableSort(soon, (e) => e.benefit.deadline!);
    _stableSort(up, (e) => e.benefit.applyFrom!);
    return SavedSections(soon: soon, now: now, upcoming: up);
  }

  /// List.sort 는 같은 값의 차례를 지켜 주지 않는다.
  static void _stableSort(List<SavedBenefit> list, DateTime Function(SavedBenefit) key) {
    final at = {for (final (i, e) in list.indexed) e: i};
    list.sort((a, b) {
      final c = key(a).compareTo(key(b));
      return c != 0 ? c : at[a]! - at[b]!;
    });
  }
}
