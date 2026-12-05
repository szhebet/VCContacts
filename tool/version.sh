#!/usr/bin/env bash
# =============================================================================
#  Вычисление версии приложения.
#
#  Формат:
#    локальная сборка:  loc-<major>.<minor>.<build>-<hash8>*
#    GitHub Actions:    gh-<major>.<minor>.<build>-<hash8>
#
#  major/minor берутся из version.properties. build:
#    - local: увеличивается в version.properties на каждом запуске;
#    - ci:    GITHUB_RUN_NUMBER (номер запуска workflow).
#
#  hash8 — первые 8 символов SHA текущего коммита. У локальной сборки в конце
#  хеша добавляется '*', чтобы визуально отличать её от CI-сборки.
#
#  Использование:
#    eval "$(tool/version.sh local)"
#    eval "$(tool/version.sh ci)"
#
#  Скрипт печатает shell-переменные APP_VERSION и APP_BUILD_NUMBER.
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

case "$MODE" in
  local)
    BUILD=$((BUILD + 1))
    printf 'MAJOR=%s\nMINOR=%s\nBUILD=%s\n' "$MAJOR" "$MINOR" "$BUILD" \
      > "$VERSION_FILE"
    HASH="$(short_hash "")"
    # '*' рядом с последней буквой хеша — признак локальной сборки.
    HASH="${HASH}*"
    VERSION="loc-${MAJOR}.${MINOR}.${BUILD}-${HASH}"
    ;;
  ci)
    # В CI BUILD — номер запуска workflow; version.properties не меняем.
    BUILD="${GITHUB_RUN_NUMBER:-$(git -C "$ROOT_DIR" rev-list --count HEAD 2>/dev/null || echo 0)}"
    [[ "$BUILD" =~ ^[0-9]+$ ]] || die "номер сборки CI должен быть числом"
    HASH="$(short_hash "${GITHUB_SHA:-}")"
    VERSION="gh-${MAJOR}.${MINOR}.${BUILD}-${HASH}"
    ;;
  *)
    die "неизвестный режим '$MODE' (ожидается local или ci)"
    ;;
esac

printf "APP_VERSION='%s'\n" "$VERSION"
printf "APP_BUILD_NUMBER='%s'\n" "$BUILD"
printf 'Версия: %s (versionCode %s)\n' "$VERSION" "$BUILD" >&2
