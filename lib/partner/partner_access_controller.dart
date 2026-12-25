import '../config/analytics_events.dart';
import '../utils/analytics_logger.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/api_client.dart';
import '../services/app_session.dart';
import 'partner_api_client.dart';

enum PartnerAccess {
  signedOut,
  unknown,
  checking,
  nonOwner,
  owner,
  unavailable
}

class PartnerStore {
  const PartnerStore(this.id, this.name, {this.role = '', this.campus = ''});
  final int id;
  final String name;

  /// 대학가(경북대·영남대·계명대). 모든 매장 계정의 매장 목록에만 실린다 — 모르면 비어 있다.
  final String campus;

  /// 이 매장에서의 역할 — 'OWNER'(사장님, 매장에 처음 붙은 계정) / 'STAFF'(직원).
  /// 모든 매장 계정이 드롭다운으로 고른 매장은 비어 있다.
  final String role;

  bool get isStoreOwner => role == 'OWNER';
}

class PartnerAccessController extends ChangeNotifier
    with WidgetsBindingObserver {
  PartnerAccessController(
      {Future<Map<String, dynamic>> Function()? loadMe,
      Future<bool> Function()? loadEnabled,
      Future<int?> Function()? loadUser})
      : _loadMe = loadMe ?? _defaultMe,
        _loadEnabled = loadEnabled ??
            (() async =>
                (await PartnerApiClient().request('config'))['enabled'] ==
                true),
        _loadUser = loadUser ?? _defaultUser;
  final Future<Map<String, dynamic>> Function() _loadMe;
  final Future<bool> Function() _loadEnabled;
  final Future<int?> Function() _loadUser;
  PartnerAccess state = PartnerAccess.unknown;
  List<PartnerStore> stores = const [];

  /// 모든 매장을 열 수 있는 팀 계정(서버 PartnerAllAccess). 붙은 매장이 없어도 파트너다.
  bool allAccess = false;
  int? userId;
  int _generation = 0;
  Future<bool>? _pending;
  Timer? _periodic;
  Timer? _expiry;
  bool _foreground = true;
  bool _disposed = false;
  bool get isOwner => state == PartnerAccess.owner;
  int get generation => _generation;

  static Future<int?> _defaultUser() async {
    final prefs = await SharedPreferences.getInstance();
    return await ApiClient.hasAccessToken() ? prefs.getInt('user_id') : null;
  }

  static Future<Map<String, dynamic>> _defaultMe() async {
    final r = await ApiClient.get('/api/partner/me/')
        .timeout(const Duration(seconds: 35));
    return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  }

  /// 지금 로그인한 계정에 매장이 붙어 있는가. 확인하지 못하면 예외를 던진다.
  static Future<bool> isLinkedAccount() async =>
      (await _defaultMe())['is_partner'] == true;

  /// 앱을 켜거나 로그인한 직후 파트너 모드로 바로 들어갈 계정인가 — 학생용 가입 화면보다 먼저 연다.
  /// 확인하지 못하면 false(원래 순서대로 간다).
  static Future<bool> opensPartnerFirst() async {
    if (ApiClient.isLab) return false;
    try {
      final me = await _defaultMe().timeout(const Duration(seconds: 8));
      final stores = me['stores'];
      if (me['is_partner'] != true || stores is! List || stores.isEmpty) {
        return false;
      }
      return (await PartnerApiClient().request('config').timeout(
              const Duration(seconds: 8)))['enabled'] ==
          true;
    } catch (_) {
      return false;
    }
  }

  void start() {
    WidgetsBinding.instance.addObserver(this);
    AppSession.revision.addListener(_sessionChanged);
    _startTimer();
    unawaited(check());
  }

  void _startTimer() {
    _periodic?.cancel();
    _periodic = Timer.periodic(
        const Duration(seconds: 25), (_) => unawaited(check(quiet: true)));
  }

  void _sessionChanged() {
    clear(PartnerAccess.signedOut);
    if (!AppSession.changing && _foreground) unawaited(check());
  }

  void clear([PartnerAccess next = PartnerAccess.unavailable]) {
    _generation++;
    _pending = null;
    _expiry?.cancel();
    state = next;
    stores = const [];
    allAccess = false;
    userId = null;
    if (!_disposed) notifyListeners();
  }

  Future<bool> check({bool quiet = false}) {
    if (ApiClient.isLab) {
      clear();
      return Future.value(false);
    }
    if (!_foreground || AppSession.changing || _disposed) {
      return Future.value(false);
    }
    if (_pending != null) return _pending!;
    if (!quiet || !isOwner) {
      state = PartnerAccess.checking;
      notifyListeners();
    }
    final generation = _generation;
    final revision = AppSession.revision.value;
    final work = _check(generation, revision);
    _pending = work;
    work.whenComplete(() {
      if (identical(_pending, work)) _pending = null;
    });
    return work;
  }

  Future<bool> _check(int generation, int revision) async {
    bool current() =>
        !_disposed &&
        _foreground &&
        generation == _generation &&
        revision == AppSession.revision.value &&
        !AppSession.changing;
    try {
      final id = await _loadUser();
      if (!current()) return false;
      if (id == null || id <= 0) {
        clear(PartnerAccess.signedOut);
        return false;
      }
      final me = await _loadMe();
      if (!current()) return false;
      if (me['is_partner'] is! bool || me['stores'] is! List) {
        throw const FormatException('권한 응답');
      }
      final parsed = <PartnerStore>[];
      for (final raw in me['stores'] as List) {
        if (raw is! Map ||
            raw['restaurant_id'] is! int ||
            (raw['restaurant_id'] as int) <= 0 ||
            raw['name'] is! String) {
          throw const FormatException('매장 응답');
        }
        parsed.add(PartnerStore(
            raw['restaurant_id'] as int, raw['name'] as String,
            role: raw['role'] is String ? raw['role'] as String : ''));
      }
      final all = me['all_access'] == true;
      if (me['is_partner'] != true || (parsed.isEmpty && !all)) {
        clear(PartnerAccess.nonOwner);
        return false;
      }
      final enabled = await _loadEnabled();
      if (!current()) return false;
      if (await _loadUser() != id || !current()) return false;
      if (!enabled) {
        clear();
        return false;
      }
      userId = id;
      stores = List.unmodifiable(parsed);
      allAccess = all;
      state = PartnerAccess.owner;
      _expiry?.cancel();
      _expiry = Timer(const Duration(seconds: 30), () => clear());
      notifyListeners();
      return true;
    } catch (_) {
      if (current()) {
        AnalyticsLogger.logEvent(AnalyticsEvents.partnerAccessFailed);
        clear();
      }
      return false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      _startTimer();
      unawaited(check());
    } else {
      _foreground = false;
      _periodic?.cancel();
      _generation++;
      _pending = null;
      _expiry?.cancel();
      this.state = PartnerAccess.unknown;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _periodic?.cancel();
    _expiry?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    AppSession.revision.removeListener(_sessionChanged);
    super.dispose();
  }
}
