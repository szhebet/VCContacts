#!/usr/bin/env bash
# =============================================================================
#  Локальная сборка APK без Docker.
#
#  Использование:
#    ./build_local.sh                 # debug, Samsung (по умолчанию)
#    ./build_local.sh test            # analyze + тесты, затем debug APK
#    ./build_local.sh debug huawei    # debug, Huawei
#    ./build_local.sh release huawei  # release, Huawei
#    ./build_local.sh release all     # release, Samsung + Huawei
#
#  По умолчанию инструмент собирает debug-вариант — именно его нужно
#  использовать для локального тестирования. Release собирается только
#  при явном указании режима.
#
#  Версия вычисляется tool/version.sh:
#    loc-<major>.<minor>.<build>-<hash8>*
#  и передаётся в приложение через --dart-define=APP_VERSION.
#
#  Нужны Flutter SDK, JDK 17 и Android SDK. Если Flutter не в PATH,
#  скрипт попробует .vcc-toolchain/flutter/bin/flutter.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

MODE="${1:-debug}"
FLAVOR="${2:-samsung}"
RUN_TESTS=0
OUT_DIR="$SCRIPT_DIR/build/app/outputs/flutter-apk"
APK_DIR="$SCRIPT_DIR/apk"

die() {
  printf 'Ошибка: %s\n' "$*" >&2
  exit 1
}

case "$MODE" in
  test)
    MODE="debug"
    RUN_TESTS=1
    ;;
  debug|release) ;;
  *) die "режим должен быть debug, release или test" ;;
esac
case "$FLAVOR" in
  samsung|huawei|all) ;;
  *) die "flavor должен быть samsung, huawei или all" ;;
esac

if [ -n "${FLUTTER_BIN:-}" ]; then
  FLUTTER="$FLUTTER_BIN"
elif command -v flutter >/dev/null 2>&1; then
  FLUTTER="$(command -v flutter)"
elif [ -x "$SCRIPT_DIR/.vcc-toolchain/flutter/bin/flutter" ]; then
  FLUTTER="$SCRIPT_DIR/.vcc-toolchain/flutter/bin/flutter"
else
  die "Flutter не найден. Добавьте его в PATH или задайте FLUTTER_BIN."
fi

# Локальный SDK из .vcc-toolchain: подхватываем, если ANDROID_HOME не задан.
if [ -z "${ANDROID_HOME:-}" ] && [ -z "${ANDROID_SDK_ROOT:-}" ] \
   && [ -d "$SCRIPT_DIR/.vcc-toolchain/android-sdk" ]; then
  export ANDROID_HOME="$SCRIPT_DIR/.vcc-toolchain/android-sdk"
  export ANDROID_SDK_ROOT="$ANDROID_HOME"
fi

# shellcheck disable=SC1090
eval "$(bash "$SCRIPT_DIR/tool/version.sh" local)"
[ -n "${APP_VERSION:-}" ] || die "tool/version.sh не вернул APP_VERSION"
[ -n "${APP_VERSION_CODE:-}" ] || die "tool/version.sh не вернул APP_VERSION_CODE"

printf '\n==> Версия: %s (versionCode %s)\n' "$APP_VERSION" "$APP_VERSION_CODE"
printf '==> Режим: %s, flavor: %s\n\n' "$MODE" "$FLAVOR"

"$FLUTTER" pub get

if [ "$RUN_TESTS" = 1 ]; then
  printf '\n==> Анализ и тесты\n'
  "$FLUTTER" analyze --no-fatal-infos
  if [ -d test ]; then
    "$FLUTTER" test --reporter expanded
  else
    echo "test/ не публикуется — тесты пропущены"
  fi
fi

if [ "$FLAVOR" = "all" ]; then
  FLAVORS=(samsung huawei)
else
  FLAVORS=("$FLAVOR")
fi

for current in "${FLAVORS[@]}"; do
  printf '\n==> Сборка %s (%s)\n' "$current" "$MODE"
  "$FLUTTER" build apk \
    "--$MODE" \
    --flavor "$current" \
    --split-per-abi \
    --target-platform android-arm64 \
    --build-name="$APP_VERSION" \
    --build-number="$APP_VERSION_CODE" \
    --dart-define="APP_VERSION=$APP_VERSION"
done

mkdir -p "$APK_DIR"
shopt -s nullglob
copied=0
for current in "${FLAVORS[@]}"; do
  for apk in "$OUT_DIR"/app-*-"$current"-"$MODE".apk; do
    cp -f "$apk" "$APK_DIR"/
    copied=$((copied + 1))
  done
done
shopt -u nullglob

[ "$copied" -gt 0 ] || die "APK не найден в $OUT_DIR"

printf '\n==> Готово. APK в %s:\n' "$APK_DIR"
ls -1 "$APK_DIR"/*"$MODE".apk
printf 'Версия: %s\n' "$APP_VERSION"
