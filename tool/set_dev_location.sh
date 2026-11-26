#!/usr/bin/env bash
# 켜져 있는 iOS 시뮬레이터·Android 에뮬레이터의 위치를 한 번에 맞춘다(기본: 경북대).
#
#   tool/set_dev_location.sh                 # 경북대
#   tool/set_dev_location.sh 영남대
#   tool/set_dev_location.sh 35.8536 128.4894  # 위도 경도 직접
#
# 시뮬레이터를 새로 부팅하면 위치가 풀릴 수 있다 — 그때 다시 돌린다.
# 앱 코드로 고정하려면 대신 --dart-define=DEV_LOCATION=35.8888,128.6103 (디버그 빌드만).
set -euo pipefail

case "${1:-경북대}" in
  경북대) LAT=35.8888; LNG=128.6103 ;;
  영남대) LAT=35.8326; LNG=128.7543 ;;
  계명대) LAT=35.8536; LNG=128.4894 ;;
  *) LAT="$1"; LNG="${2:?경도도 넣어 주세요: tool/set_dev_location.sh 위도 경도}" ;;
esac

done_any=0

if command -v xcrun >/dev/null 2>&1; then
  while read -r udid; do
    [ -z "$udid" ] && continue
    xcrun simctl location "$udid" set "$LAT,$LNG"
    echo "iOS 시뮬레이터 $udid → $LAT,$LNG"
    done_any=1
  done < <(xcrun simctl list devices booted | grep -oE '[0-9A-F-]{36}' || true)
fi

if command -v adb >/dev/null 2>&1; then
  while read -r serial; do
    [ -z "$serial" ] && continue
    adb -s "$serial" emu geo fix "$LNG" "$LAT" >/dev/null   # adb 는 경도가 먼저
    echo "Android 에뮬레이터 $serial → $LAT,$LNG"
    done_any=1
  done < <(adb devices | awk '/^emulator-[0-9]+\tdevice/{print $1}')
fi

[ "$done_any" = 1 ] || echo "켜져 있는 시뮬레이터·에뮬레이터가 없습니다."
