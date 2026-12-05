#!/usr/bin/env bash
# =============================================================================
#  Создание release-ключа для подписи VCContacts.
#
#  Результат:
#    android/release.jks        — keystore для локальной сборки
#    android/key.properties     — пароли и alias для Gradle
#    android/release.jks.b64    — тот же keystore в base64 для GitHub Secrets
#
#  Оба первых файла исключены из git и Docker-контекста. base64-файл нужен
#  только для загрузки секрета в GitHub; после этого его лучше удалить.
#
#  Использование:
#    ./create_release_key.sh
#
#  Скрипт не перезаписывает существующие ключи: потеря/замена signing key
#  ломает обновления уже установленного приложения.
# =============================================================================
set -euo pipefail
umask 077

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ANDROID_DIR="$SCRIPT_DIR/android"
KEYSTORE="$ANDROID_DIR/release.jks"
KEY_PROPERTIES="$ANDROID_DIR/key.properties"
KEYSTORE_B64="$ANDROID_DIR/release.jks.b64"

DEFAULT_ALIAS="vccontacts"
DEFAULT_DN="CN=VCContacts, O=VCContacts, C=RU"
VALIDITY_DAYS=10000

die() {
  printf 'Ошибка: %s\n' "$*" >&2
  exit 1
}

info() {
  printf '==> %s\n' "$*"
}

command -v keytool >/dev/null 2>&1 || die "keytool не найден. Установите JDK 17."
command -v base64 >/dev/null 2>&1 || die "base64 не найден."

[ -d "$ANDROID_DIR" ] || die "каталог $ANDROID_DIR не найден — запустите скрипт из корня проекта"

if [ -e "$KEYSTORE" ] || [ -e "$KEY_PROPERTIES" ]; then
  cat >&2 <<EOF
Уже существует один из файлов:
  $KEYSTORE
  $KEY_PROPERTIES

Скрипт не перезаписывает release-ключи: это сломало бы обновления
уже установленного приложения.

Если вы точно хотите создать новый ключ:
  1. сохраните текущий release.jks и пароли в надёжном месте;
  2. удалите android/release.jks и android/key.properties;
  3. запустите скрипт снова.
EOF
  exit 1
fi

printf '\n'
printf 'Создание release-ключа VCContacts\n'
printf '=================================\n\n'

read -r -p "Alias ключа [$DEFAULT_ALIAS]: " ALIAS
ALIAS="${ALIAS:-$DEFAULT_ALIAS}"
[ -n "$ALIAS" ] || die "alias не может быть пустым"

read -r -p "Distinguished Name [$DEFAULT_DN]: " DN
DN="${DN:-$DEFAULT_DN}"
[ -n "$DN" ] || die "Distinguished Name не может быть пустым"

read -r -s -p "Пароль keystore: " STORE_PASSWORD
printf '\n'
read -r -s -p "Повторите пароль keystore: " STORE_PASSWORD_CONFIRM
printf '\n'

[ "$STORE_PASSWORD" = "$STORE_PASSWORD_CONFIRM" ] || die "пароли keystore не совпадают"
[ "${#STORE_PASSWORD}" -ge 6 ] || die "пароль keystore должен содержать минимум 6 символов"
case "$STORE_PASSWORD" in
  ' '*|*' ') die "пароль не должен начинаться или заканчиваться пробелом" ;;
esac

read -r -s -p "Пароль ключа (Enter — как у keystore): " KEY_PASSWORD
printf '\n'

if [ -z "$KEY_PASSWORD" ]; then
  KEY_PASSWORD="$STORE_PASSWORD"
  # PKCS12 не поддерживает разные пароли хранилища и ключа.
  STORE_TYPE="PKCS12"
else
  read -r -s -p "Повторите пароль ключа: " KEY_PASSWORD_CONFIRM
  printf '\n'
  [ "$KEY_PASSWORD" = "$KEY_PASSWORD_CONFIRM" ] || die "пароли ключа не совпадают"
  [ "${#KEY_PASSWORD}" -ge 6 ] || die "пароль ключа должен содержать минимум 6 символов"
  case "$KEY_PASSWORD" in
    ' '*|*' ') die "пароль не должен начинаться или заканчиваться пробелом" ;;
  esac
  # JKS позволяет задать отдельный пароль ключа.
  STORE_TYPE="JKS"
fi

SUCCESS=0
cleanup_on_error() {
  if [ "$SUCCESS" -ne 1 ]; then
    rm -f "$KEYSTORE" "$KEY_PROPERTIES" "$KEYSTORE_B64"
  fi
}
trap cleanup_on_error EXIT

info "Генерация keystore (${STORE_TYPE}, RSA 4096, ${VALIDITY_DAYS} дней)"
# Пароли передаются через переменные окружения, а не через argv:
# иначе они были бы видны в списке процессов.
VCC_STORE_PASSWORD="$STORE_PASSWORD" \
VCC_KEY_PASSWORD="$KEY_PASSWORD" \
keytool -genkeypair \
  -keystore "$KEYSTORE" \
  -storetype "$STORE_TYPE" \
  -storepass:env VCC_STORE_PASSWORD \
  -keypass:env VCC_KEY_PASSWORD \
  -alias "$ALIAS" \
  -keyalg RSA \
  -keysize 4096 \
  -validity "$VALIDITY_DAYS" \
  -dname "$DN"

# Java Properties: значения экранируются, чтобы пароли со спецсимволами
# читались Gradle так же, как были введены.
escape_properties_value() {
  local value="$1"
  value="${value//\\/\\\\}"
  value="${value//$'\t'/\\t}"
  value="${value//$'\r'/\\r}"
  value="${value//$'\n'/\\n}"
  printf '%s' "$value"
}

{
  printf 'storeFile=release.jks\n'
  printf 'storePassword=%s\n' "$(escape_properties_value "$STORE_PASSWORD")"
  printf 'keyAlias=%s\n' "$(escape_properties_value "$ALIAS")"
  printf 'keyPassword=%s\n' "$(escape_properties_value "$KEY_PASSWORD")"
} > "$KEY_PROPERTIES"

chmod 600 "$KEYSTORE" "$KEY_PROPERTIES"

info "Проверка keystore"
VCC_STORE_PASSWORD="$STORE_PASSWORD" \
  keytool -list -keystore "$KEYSTORE" \
    -storepass:env VCC_STORE_PASSWORD -alias "$ALIAS" >/dev/null

info "Подготовка base64 для GitHub Secrets"
if ! base64 -w0 "$KEYSTORE" > "$KEYSTORE_B64" 2>/dev/null; then
  # macOS: у base64 нет -w0.
  base64 "$KEYSTORE" | tr -d '\n' > "$KEYSTORE_B64"
fi
chmod 600 "$KEYSTORE_B64"

SUCCESS=1

cat <<EOF

Готово.
=======

  android/release.jks        — keystore для локальной release-сборки
  android/key.properties     — пароли и alias для Gradle
  android/release.jks.b64    — keystore в base64 для GitHub Secrets

Проверить локально:
  keytool -list -v -keystore android/release.jks -alias "$ALIAS"
  flutter build apk --release --flavor samsung

GitHub Secrets (Settings → Secrets and variables → Actions):
  ANDROID_KEYSTORE_BASE64    = содержимое android/release.jks.b64
  ANDROID_KEYSTORE_PASSWORD  = пароль keystore
  ANDROID_KEY_ALIAS          = $ALIAS
  ANDROID_KEY_PASSWORD       = пароль ключа

Через gh CLI из корня репозитория:
  gh secret set ANDROID_KEYSTORE_BASE64 < android/release.jks.b64
  gh secret set ANDROID_KEY_ALIAS --body "$ALIAS"
  gh secret set ANDROID_KEYSTORE_PASSWORD
  gh secret set ANDROID_KEY_PASSWORD

После загрузки секретов удалите android/release.jks.b64.

ВАЖНО: сохраните android/release.jks и оба пароля в надёжном месте.
Без них нельзя будет выпускать обновления приложения.
EOF
