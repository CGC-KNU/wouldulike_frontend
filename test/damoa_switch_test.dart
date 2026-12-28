import 'package:flutter_test/flutter_test.dart';
import 'package:new1/services/app_config_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<SharedPreferences> start(Map<String, Object> saved) async {
    SharedPreferences.setMockInitialValues(saved);
    final prefs = await SharedPreferences.getInstance();
    AppConfigService.restore(prefs);
    return prefs;
  }

  test('처음에는 꺼짐', () async {
    await start({});
    expect(AppConfigService.damoaEnabled, isFalse);
  });

  test('허브에서 켜고 끈 값을 따르고 기억한다', () async {
    final prefs = await start({});
    await AppConfigService.applyFeatures({'features': {'damoa': true}});
    expect(AppConfigService.damoaEnabled, isTrue);
    AppConfigService.restore(prefs);
    expect(AppConfigService.damoaEnabled, isTrue);
    await AppConfigService.applyFeatures({'features': {'damoa': false}});
    AppConfigService.restore(prefs);
    expect(AppConfigService.damoaEnabled, isFalse);
  });

  test('값이 없는 응답(오류 등)은 마지막 값을 바꾸지 않는다', () async {
    await start({'feature_damoa': true});
    await AppConfigService.applyFeatures({'detail': '서버 오류'});
    await AppConfigService.applyFeatures({'features': {'damoa': 'false'}});
    expect(AppConfigService.damoaEnabled, isTrue);
  });
}
