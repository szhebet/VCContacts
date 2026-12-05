#!/usr/bin/env bash
# =============================================================================
#  Вычисление версии приложения.
#
#  Формат:
#    локальная сборка:  loc-<major>.<minor>.<build>-<hash8>*
#    GitHub Actions:    gh-<major>.<minor>.<build>-<hash8>
#
#  Источники major/minor/build:
#    - local: version.properties (build увеличивается на каждом запуске);
#    - ci, тег vX.Y.Z: major/minor/build берутся из тега;
#    - ci, не тег (debug/PR): major/minor из version.properties,
#      build = GITHUB_RUN_NUMBER.
#
#  hash8 — первые 8 символов SHA текущего коммита. У локальной сборки в конце
#  хеша добавляется '*', чтобы визуально отличать её от CI-сборки.
#
#  versionCode — числовое представление major.minor.build:
#      major * 1_000_000_000 + minor * 1_000_000 + build
#  (с запасом под ABI-смещение Flutter при --split-per-abi).
#
#  Использование:
#    eval "$(tool/version.sh local)"
#    eval "$(tool/version.sh ci)"
#
#  Скрипт печатает shell-переменные APP_VERSION, APP_BUILD_NUMBER и
#  APP_VERSION_CODE.
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
VERSION_FILE="$ROOT_DIR/version.properties"
MODE="${1:-local}"

die() {
  printf 'version.sh: %s\n' "$*" >&2
  exit 1
}

[ -f "$VERSION_FILE" ] || die "не найден $VERSION_FILE"

# shellcheck disable=SC1090
source "$VERSION_FILE"

[ -n "${MAJOR:-}" ] || die "в version.properties не задан MAJOR"
[ -n "${MINOR:-}" ] || die "в version.properties не задан MINOR"
[ -n "${BUILD:-}" ] || die "в version.properties не задан BUILD"

[[ "$MAJOR" =~ ^[0-9]+$ ]] || die "MAJOR должен быть числом"
[[ "$MINOR" =~ ^[0-9]+$ ]] || die "MINOR должен быть числом"
[[ "$BUILD" =~ ^[0-9]+$ ]] || die "BUILD должен быть числом"

short_hash() {
  local hash="${1:-}"
  if [ -z "$hash" ]; then
    hash="$(git -C "$ROOT_DIR" rev-parse HEAD 2>/dev/null || true)"
  fi
  if [ -z "$hash" ]; then
    hash="0000000000000000000000000000000000000000"
  fi
  printf '%s' "${hash:0:8}"
}

version_code() {
  local major=$((10#$1))
  local minor=$((10#$2))
  local build=$((10#$3))
  [ "$build" -le 999999 ] || die "build должен быть не больше 999999"
  local code=$((major * 1000000000 + minor * 1000000 + build))
  # Оставляем запас под ABI-смещение Flutter (до 2000 на ABI).
  [ "$code" -le 2099000000 ] ||
    die "versionCode $code слишком велик для Android (максимум 2100000000)"
  printf '%s' "$code"
}

case "$MODE" in
  local)
    BUILD=$((BUILD + 1))
    printf 'MAJOR=%s\nMINOR=%s\nBUILD=%s\n' "$MAJOR" "$MINOR" "$BUILD" \
      > "$VERSION_FILE"
    HASH="$(short_hash "")"
    # '*' рядом с последней буквой хеша — признак локальной сборки.
    HASH="${HASH}*"
    VERSION="loc-${MAJOR}.${MINOR}.${BUILD}-${HASH}"
    VERSION_CODE="$(version_code "$MAJOR" "$MINOR" "$BUILD")"
    ;;
  ci)
    if [ "${GITHUB_REF_TYPE:-}" = "tag" ]; then
      TAG="${GITHUB_REF_NAME:-}"
      [[ "$TAG" =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)$ ]] ||
        die "тег '$TAG' должен иметь формат v<major>.<minor>.<build>"
      MAJOR="${BASH_REMATCH[1]}"
      MINOR="${BASH_REMATCH[2]}"
      BUILD="${BASH_REMATCH[3]}"
    else
      # Debug/PR-сборка без тега: версия всё ещё нужна для «О программе».
      BUILD="${GITHUB_RUN_NUMBER:-$(git -C "$ROOT_DIR" rev-list --count HEAD 2>/dev/null || echo 0)}"
      [[ "$BUILD" =~ ^[0-9]+$ ]] || die "номер сборки CI должен быть числом"
    fi
    HASH="$(short_hash "${GITHUB_SHA:-}")"
    VERSION="gh-${MAJOR}.${MINOR}.${BUILD}-${HASH}"
    VERSION_CODE="$(version_code "$MAJOR" "$MINOR" "$BUILD")"
    ;;
  *)
    die "неизвестный режим '$MODE' (ожидается local или ci)"
    ;;
esac

printf "APP_VERSION='%s'\n" "$VERSION"
printf "APP_BUILD_NUMBER='%s'\n" "$BUILD"
printf "APP_VERSION_CODE='%s'\n" "$VERSION_CODE"
printf 'Версия: %s (versionCode %s)\n' "$VERSION" "$VERSION_CODE" >&2
