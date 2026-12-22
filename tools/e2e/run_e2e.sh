#!/usr/bin/env bash
# 에뮬레이터에서 PinPiece 자동 테스트를 돌린다. .github/workflows/e2e.yml 이 부른다.
# 사용법: bash tools/e2e/run_e2e.sh <phone|fold|tablet> [en|ko] [0|1] [0|1]
#   두 번째: 기기 언어(ko 면 한국어·서울 시간대, 집 나라 한국). 세 번째: 1 이면 설정 "받은 사진도 여행 폴더에 넣기" 켬.
#   네 번째: 1 이면 "미디어 관리" 권한을 주지 않고, 옮길 때 뜨는 시스템 허용 창을 사람처럼 눌러 준다
#   (창이 실제로 뜨는지 확인. 창이 안 뜨면 이름 바꾸기가 끝나지 않아 실패한다).
# 결과: e2e-out/ (test.txt, 사진별 결과 summary.md, 화면 캡처 shots/, logcat.txt)
set -uo pipefail
PROFILE="${1:-phone}"
LANG_CODE="${2:-en}"
TAKE="${3:-0}"
CONSENT="${4:-0}"
PERF="${5:-0}"  # 1 이면 마지막에 앱 시작 속도 재기(startup_perf_test)
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/e2e-out"
PKG=app.travels.pinpiece  # tools/make_apk.py APP_ID 와 같아야 한다
mkdir -p "$OUT/shots"

adb wait-for-device
adb shell 'while [ "$(getprop sys.boot_completed)" != 1 ]; do sleep 1; done' </dev/null
DEV=$(adb devices | awk 'NR==2{print $1}')
SDK=$(adb shell getprop ro.build.version.sdk </dev/null | tr -d '\r')
echo "기기 $DEV, 안드로이드 API $SDK, 화면 $PROFILE"
for k in window_animation_scale transition_animation_scale animator_duration_scale; do
  adb shell settings put global $k 0 </dev/null
done
case "$PROFILE" in
  tablet) adb shell wm size 1600x2560 </dev/null; adb shell wm density 320 </dev/null ;;
  fold)   adb shell wm size 1812x2176 </dev/null; adb shell wm density 420 </dev/null ;;
esac
adb shell wm size </dev/null

# 한국어 환경: 에뮬레이터 옵션(-change-locale)이 안 먹었으면 root 로 바꾸고 화면 시스템을 다시 띄운다.
if [ "$LANG_CODE" = ko ]; then
  loc=$(adb shell getprop persist.sys.locale </dev/null | tr -d '\r')
  if [ "$loc" != ko-KR ]; then
    adb root </dev/null; sleep 3; adb wait-for-device
    adb shell "setprop persist.sys.locale ko-KR; setprop persist.sys.timezone Asia/Seoul; stop; sleep 2; start" </dev/null
    sleep 40
    for _ in $(seq 1 60); do adb shell pm path android </dev/null >/dev/null 2>&1 && break; sleep 2; done
  fi
  adb shell "setprop persist.sys.timezone Asia/Seoul" </dev/null 2>/dev/null || true
  echo "언어 $(adb shell getprop persist.sys.locale </dev/null | tr -d '\r'), 시간대 $(adb shell date +%Z </dev/null | tr -d '\r')"
  GEN_ARGS=(--lang ko --home KR)
else
  GEN_ARGS=()
fi
[ "$TAKE" = 1 ] && GEN_ARGS+=(--take-received)

# 1) 시험 사진 만들어 넣기
rm -rf /tmp/e2e
python3 "$ROOT/tools/e2e/make_test_photos.py" --out /tmp/e2e "${GEN_ARGS[@]}" || exit 1
mapfile -t FILES < <(cd /tmp/e2e/files && find . -type f | sed 's|^\./||' | sort)
# 부팅 직후에는 미디어 저장소가 아직 준비 중이라 파일 만들기가 거부될 수 있다. 써지는지 확인하고 시작.
for _ in $(seq 1 60); do
  adb shell "mkdir -p /sdcard/DCIM/Camera && touch /sdcard/DCIM/Camera/.probe && rm /sdcard/DCIM/Camera/.probe" </dev/null >/dev/null 2>&1 && break
  sleep 2
done
sleep 10
PUSH_FAIL=0
for f in "${FILES[@]}"; do
  d=$(dirname "$f")
  ok=0
  for try in 1 2 3 4 5 6; do
    adb shell mkdir -p "'/sdcard/$d'" </dev/null >/dev/null 2>&1
    if adb push "/tmp/e2e/files/$f" "/sdcard/$d/" </dev/null >/dev/null 2>&1; then ok=1; break; fi
    sleep $((try * 2))
  done
  if [ $ok = 0 ]; then
    # 마지막 방법: 임시 폴더에 넣고 기기 안에서 복사
    adb push "/tmp/e2e/files/$f" /data/local/tmp/e2e.tmp </dev/null >/dev/null 2>&1 \
      && adb shell "cp /data/local/tmp/e2e.tmp '/sdcard/$f' && touch -d @$(stat -c %Y "/tmp/e2e/files/$f") '/sdcard/$f'" </dev/null \
      && ok=1
  fi
  if [ $ok = 0 ]; then echo "사진 넣기 실패: $f"; PUSH_FAIL=$((PUSH_FAIL + 1)); fi
done
echo "사진 넣기: ${#FILES[@]}장 중 실패 $PUSH_FAIL장"
sleep 3
q() { adb shell content query --uri content://media/external/file --projection _display_name:relative_path:datetaken --where "\"media_type=1 OR media_type=3\"" </dev/null; }
n=$(q | grep -c "Row:" || true)
if [ "$n" -lt "${#FILES[@]}" ]; then
  echo "미디어 목록에 $n/${#FILES[@]}장. 스캔을 요청해요."
  for f in "${FILES[@]}"; do
    adb shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file:///sdcard/${f// /%20}" </dev/null >/dev/null
  done
  adb shell content call --uri content://media --method scan_volume --arg external_primary </dev/null >/dev/null 2>&1 || true
  sleep 8
fi
q | tee "$OUT/media-before.txt"
echo "미디어 목록: $(grep -c 'Row:' "$OUT/media-before.txt")장"

# 2) 앱이 깔리면 바로 권한을 준다(사람이 누르는 권한 창 없이).
(
  for _ in $(seq 1 1200); do
    if adb shell pm list packages </dev/null 2>/dev/null | grep -q "package:$PKG"; then
      adb shell pm grant $PKG android.permission.READ_MEDIA_IMAGES </dev/null >/dev/null 2>&1
      adb shell pm grant $PKG android.permission.READ_MEDIA_VIDEO </dev/null >/dev/null 2>&1
      adb shell pm grant $PKG android.permission.READ_EXTERNAL_STORAGE </dev/null >/dev/null 2>&1
      adb shell pm grant $PKG android.permission.ACCESS_MEDIA_LOCATION </dev/null >/dev/null 2>&1
      if [ "$CONSENT" = 1 ]; then
        adb shell appops set $PKG MANAGE_MEDIA default </dev/null >/dev/null 2>&1
      else
        adb shell appops set $PKG MANAGE_MEDIA allow </dev/null >/dev/null 2>&1
      fi
    fi
    sleep 1
  done
) &
GRANT=$!
# 3) 테스트 도는 동안 15초마다 화면을 찍어 둔다.
(
  i=0
  while true; do
    sleep 15
    i=$((i + 1))
    adb exec-out screencap -p > "$OUT/shots/$(printf '%03d' $i).png" 2>/dev/null </dev/null
  done
) &
SHOTS=$!
# 3-1) 허용 창 누르기(CONSENT=1): MediaProvider 의 "허용/Allow" 버튼을 찾아 누르고 기록한다.
: > "$OUT/consent.txt"
TAPPER=""
if [ "$CONSENT" = 1 ]; then
  (
    while true; do
      sleep 2
      TOP=$(adb shell dumpsys activity activities </dev/null 2>/dev/null | grep -m1 -E 'mResumedActivity|topResumedActivity')
      echo "$TOP" | grep -q 'providers.media' || continue
      echo "E2E| consent dialog seen: $(echo "$TOP" | grep -oE '[a-z.]+providers\.media[a-z.]*/[A-Za-z.]+' | head -1)" >> "$OUT/consent.txt"
      # 화면 구조 읽기: 파일로 덤프(실패하면 이유를 남긴다).
      ERR=$(adb shell "uiautomator dump /data/local/tmp/pp_ui.xml 2>&1" </dev/null | tr -d '\r' | tail -1)
      X=$(adb shell cat /data/local/tmp/pp_ui.xml </dev/null 2>/dev/null)
      adb shell rm -f /data/local/tmp/pp_ui.xml </dev/null >/dev/null 2>&1
      B=""
      if echo "$X" | grep -q 'providers.media'; then
        B=$(echo "$X" | grep -oE 'text="(허용|Allow|ALLOW)"[^>]*bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' | head -1 | grep -oE '\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]')
        [ -z "$B" ] && echo "E2E| consent dialog: no allow button ($(echo "$X" | grep -oE 'text="[^"]+"' | head -8 | tr '\n' ' '))" >> "$OUT/consent.txt"
      else
        echo "E2E| consent dialog: screen dump failed ($ERR)" >> "$OUT/consent.txt"
      fi
      if [ -z "$B" ]; then
        # 덤프가 안 되면: 화면을 한 번 찍어 두고(진단용), 창 위치로 오른쪽 아래 "허용" 버튼 자리를 누른다.
        if [ ! -s "$OUT/consent-shot.b64" ]; then
          adb exec-out screencap -p </dev/null 2>/dev/null | base64 -w0 > "$OUT/consent-shot.b64"
        fi
        F=$(adb shell dumpsys window windows </dev/null 2>/dev/null | tr -d '\r' | awk '/Window\{.*PermissionActivity/{f=1} f&&/mFrame=|frame=/{print; exit}' | grep -oE '\[-?[0-9]+,-?[0-9]+\]\[[0-9]+,[0-9]+\]' | head -1)
        D=$(adb shell wm density </dev/null | tr -d '\r' | grep -oE '[0-9]+' | tail -1)
        if [ -n "$F" ] && [ -n "$D" ]; then
          set -- $(echo "$F" | grep -oE '[0-9]+')
          TX=$(( $3 - 52 * D / 160 )); TY=$(( $4 - 28 * D / 160 ))
          adb shell input tap $TX $TY </dev/null
          echo "E2E| consent dialog tapped by position ($TX,$TY in $F, density $D)" >> "$OUT/consent.txt"
          sleep 3
        else
          echo "E2E| consent dialog: no window frame" >> "$OUT/consent.txt"
        fi
        continue
      fi
      set -- $(echo "$B" | grep -oE '[0-9]+')
      adb shell input tap $((($1 + $3) / 2)) $((($2 + $4) / 2)) </dev/null
      echo "E2E| consent dialog tapped" >> "$OUT/consent.txt"
    done
  ) &
  TAPPER=$!
fi
# 3-2) 폴더 접근 창 누르기: 이름 바꾸기가 여는 폴더 고르기 화면(DocumentsUI)에서 "이 폴더 사용", 이어서 "허용".
: > "$OUT/folder-access.txt"
(
  while true; do
    sleep 2
    TOP=$(adb shell dumpsys activity activities </dev/null 2>/dev/null | grep -m1 -E 'mResumedActivity|topResumedActivity')
    echo "$TOP" | grep -q 'documentsui' || continue
    adb shell "uiautomator dump /data/local/tmp/pp_doc.xml >/dev/null 2>&1" </dev/null
    X=$(adb shell cat /data/local/tmp/pp_doc.xml </dev/null 2>/dev/null)
    adb shell rm -f /data/local/tmp/pp_doc.xml </dev/null >/dev/null 2>&1
    B=$(echo "$X" | grep -oE 'text="(이 폴더 사용|USE THIS FOLDER|Use this folder|허용|ALLOW|Allow)"[^>]*bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' | head -1)
    if [ -z "$B" ]; then
      echo "E2E| folder access: no button ($(echo "$X" | grep -oE 'text="[^"]+"' | head -10 | tr '\n' ' '))" >> "$OUT/folder-access.txt"
      continue
    fi
    W=$(echo "$B" | grep -oE 'text="[^"]+"' | head -1)
    set -- $(echo "$B" | grep -oE '\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]' | grep -oE '[0-9]+')
    adb shell input tap $((($1 + $3) / 2)) $((($2 + $4) / 2)) </dev/null
    echo "E2E| folder access tapped $W" >> "$OUT/folder-access.txt"
  done
) &
DOCTAP=$!
# 3-3) 에뮬레이터의 시스템 UI가 느려서 "응답하지 않음" 창이 뜨면 "대기"를 눌러 닫는다(앱 문제가 아니라 에뮬레이터 부하).
: > "$OUT/anr.txt"
(
  while true; do
    sleep 4
    adb shell dumpsys window windows </dev/null 2>/dev/null | grep -q 'Application Not Responding' || continue
    adb shell "uiautomator dump /data/local/tmp/pp_anr.xml >/dev/null 2>&1" </dev/null
    X=$(adb shell cat /data/local/tmp/pp_anr.xml </dev/null 2>/dev/null)
    adb shell rm -f /data/local/tmp/pp_anr.xml </dev/null >/dev/null 2>&1
    B=$(echo "$X" | grep -oE 'text="(대기|Wait|WAIT)"[^>]*bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' | head -1)
    [ -z "$B" ] && continue
    set -- $(echo "$B" | grep -oE '\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]' | grep -oE '[0-9]+')
    adb shell input tap $((($1 + $3) / 2)) $((($2 + $4) / 2)) </dev/null
    echo "E2E| not-responding dialog: tapped wait ($(echo "$X" | grep -oE 'text="[^"]*응답[^"]*"|text="[^"]*isn.t responding[^"]*"' | head -1))" >> "$OUT/anr.txt"
  done
) &
ANRTAP=$!
adb logcat -c </dev/null

# 4) 테스트
SPEC=$(base64 -w0 /tmp/e2e/spec.json)
cd "$ROOT/spike"
flutter test integration_test/sort_test.dart -d "$DEV" \
  --dart-define=E2E_SPEC="$SPEC" --dart-define=E2E_PROFILE="$PROFILE-$LANG_CODE" --dart-define=E2E_TAKE_RECEIVED=$([ "$TAKE" = 1 ] && echo true || echo false) --dart-define=E2E_CONSENT=$([ "$CONSENT" = 1 ] && echo true || echo false) --reporter expanded 2>&1 | tee "$OUT/test.txt"
RC=${PIPESTATUS[0]}
# 이어서: 직접 만든 폴더의 스탬프와 이름만 바꾸기(같은 기기, 정리 테스트가 끝난 뒤)
# 이름 바꾸기 시험 파일: DCIM·Pictures 밖 폴더(SdCardBackUp/세부여행: GPS 사진 2장 + 동영상 1개)와
# 일본여행 폴더의 동영상(사진은 테스트가 만든다). 정리 테스트가 건드리지 않게 정리 테스트 뒤에 넣는다.
rm -rf /tmp/e2e-rename && mkdir -p /tmp/e2e-rename
python3 - "$ROOT/tools/e2e" /tmp/e2e-rename <<'PY'
import sys, datetime
sys.path.insert(0, sys.argv[1])
import make_test_photos as m
for i in range(2):
    m.make(f"{sys.argv[2]}/e2e_cebu_{i}.jpg", datetime.datetime(2018, 10, 12, 10 + i), gps=(10.3157, 123.8854), label=f"cebu {i}")
PY
cp "$ROOT/tools/e2e/fixtures/clip_cebu.mp4" /tmp/e2e-rename/e2e_cebu_clip.mp4
touch -d '2018-10-12 11:30:00' /tmp/e2e-rename/e2e_cebu_clip.mp4
adb shell mkdir -p "'/sdcard/SdCardBackUp/세부여행'" "'/sdcard/Pictures/일본여행'" </dev/null
for f in /tmp/e2e-rename/*; do adb push "$f" "/sdcard/SdCardBackUp/세부여행/" </dev/null >/dev/null; done
adb push "$ROOT/tools/e2e/fixtures/clip_jp.mp4" "/sdcard/Pictures/일본여행/e2e_jp_clip.mp4" </dev/null >/dev/null
for f in SdCardBackUp/세부여행/e2e_cebu_0.jpg SdCardBackUp/세부여행/e2e_cebu_1.jpg SdCardBackUp/세부여행/e2e_cebu_clip.mp4 Pictures/일본여행/e2e_jp_clip.mp4; do
  adb shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file:///sdcard/$f" </dev/null >/dev/null
done
sleep 5
adb shell content query --uri content://media/external/file --projection _display_name:relative_path:media_type --where "\"_display_name LIKE 'e2e_%clip%' OR _display_name LIKE 'e2e_cebu%'\"" </dev/null | sed 's/^/E2E| rename fixture: /'
flutter test integration_test/rename_test.dart -d "$DEV" --dart-define=E2E_CONSENT=$([ "$CONSENT" = 1 ] && echo true || echo false) --reporter expanded 2>&1 | tee "$OUT/rename.txt"
RC2=${PIPESTATUS[0]}
[ "$RC" = 0 ] && RC=$RC2
if [ "$PERF" = 1 ]; then
  flutter test integration_test/startup_perf_test.dart -d "$DEV" --reporter expanded 2>&1 | tee "$OUT/perf.txt"
  RC3=${PIPESTATUS[0]}
  [ "$RC" = 0 ] && RC=$RC3
fi
kill $GRANT $SHOTS $TAPPER $DOCTAP $ANRTAP 2>/dev/null
adb logcat -d </dev/null > "$OUT/logcat.txt"
q > "$OUT/media-after.txt"
# 4-1) 앱 아이콘 확인용: 홈 화면에서 앱 서랍을 열어 한 장 찍는다(앱이 남아 있을 때만 보인다).
adb shell input keyevent KEYCODE_HOME </dev/null; sleep 2
WH=$(adb shell wm size </dev/null | grep -oE '[0-9]+x[0-9]+' | tail -1)
W=${WH%x*}; H=${WH#*x}
if [ -n "$W" ] && [ -n "$H" ]; then
  adb shell input swipe $((W / 2)) $((H * 4 / 5)) $((W / 2)) $((H / 5)) 300 </dev/null; sleep 3
  adb exec-out screencap -p > "$OUT/shots/launcher.png" 2>/dev/null </dev/null
  adb shell input keyevent KEYCODE_HOME </dev/null
fi
find "$OUT/shots" -size 0 -delete

# 5) 요약
{
  echo "## PinPiece 자동 테스트: $PROFILE, $LANG_CODE, 받은 사진 넣기 $([ "$TAKE" = 1 ] && echo 켬 || echo 끔), 허용 창 $([ "$CONSENT" = 1 ] && echo 누름 || echo 없음) (API $SDK)"
  echo
  if [ "$RC" = 0 ]; then echo "결과: 통과"; else echo "결과: **실패**"; fi
  echo
  echo '```'
  grep -h "E2E|" "$OUT/test.txt" "$OUT/rename.txt" $( [ -f "$OUT/perf.txt" ] && echo "$OUT/perf.txt" ) "$OUT/logcat.txt" | sed 's/.*E2E| //' | awk '!seen[$0]++'
  grep -m3 -iE 'Background activity (launch|start) blocked|Abort background activity|BAL_BLOCK' "$OUT/logcat.txt" | sed 's/^/BAL: /' | cut -c1-200
  [ -s "$OUT/folder-access.txt" ] && { echo "폴더 접근 창 누른 횟수: $(grep -c 'tapped' "$OUT/folder-access.txt")"; sed 's/.*E2E| //' "$OUT/folder-access.txt" | awk '!seen[$0]++' | head -12; }
  [ -s "$OUT/anr.txt" ] && { echo "응답 없음 창 닫은 횟수: $(grep -c 'tapped' "$OUT/anr.txt")"; sed 's/.*E2E| //' "$OUT/anr.txt" | awk '!seen[$0]++' | head -3; }
  [ -s "$OUT/consent.txt" ] && { echo "허용 창 누른 횟수: $(grep -c 'tapped' "$OUT/consent.txt")"; sed 's/.*E2E| //' "$OUT/consent.txt" | awk '!seen[$0]++' | head -20; }
  echo '```'
} > "$OUT/summary.md"
cat "$OUT/summary.md"
[ -n "${GITHUB_STEP_SUMMARY:-}" ] && cat "$OUT/summary.md" >> "$GITHUB_STEP_SUMMARY"
# 허용 창 화면(덤프가 안 됐을 때 한 번 찍은 것)을 로그에 남긴다. 합성 시험 화면이라 개인 정보 없음.
[ -s "$OUT/consent-shot.b64" ] && fold -w 60000 "$OUT/consent-shot.b64" | sed 's/^/CONSENT_SHOT /'
exit "$RC"
