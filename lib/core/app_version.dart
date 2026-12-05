/// Версия сборки, подставляемая скриптами сборки:
///
///     --dart-define=APP_VERSION=loc-0.1.1-abcdef12*
///
/// Формат: <loc|gh>-<major>.<minor>.<build>-<hash8>.
/// У локальных сборок в конце хеша стоит '*'.
///
/// Значение по умолчанию нужно только для `flutter run`/IDE-сборок,
/// запущенных в обход build_local.sh и GitHub Actions.
const String appVersion = String.fromEnvironment(
  'APP_VERSION',
  defaultValue: 'loc-0.0.0-00000000*',
);
