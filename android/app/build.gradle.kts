import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

// -----------------------------------------------------------------------------
// Подпись релиза.
//
// android/key.properties (в git не попадает) содержит:
//   storeFile=release.jks
//   storePassword=...
//   keyAlias=...
//   keyPassword=...
//
// storeFile разрешается относительно каталога android/ (rootProject), поэтому
// в CI достаточно положить файл в android/release.jks. Если key.properties
// нет, release собирается debug-ключом (с предупреждением), чтобы локальные
// и Docker-сборки не требовали секретов. CI-release job проверяет наличие
// секретов до сборки.
// -----------------------------------------------------------------------------
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}
val hasReleaseSigning = keystorePropertiesFile.exists()

android {
    namespace = "com.vccontacts.app"
    // compileSdk 35: часть плагинов (flutter_plugin_android_lifecycle и др.)
    // компилируется против SDK 35; AGP допускает более высокий compileSdk
    // при низком targetSdk — на поведение рантайма не влияет.
    compileSdk = 35
    ndkVersion = "25.1.8937393"

    compileOptions {
        // AGP 8.x требует Java 17 — согласовано с JDK в Docker-образе
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    defaultConfig {
        applicationId = "com.vccontacts.app"
        // ML Kit Text Recognition v2 и camera требуют minSdk 21+,
        // opencv_dart (детекция контура) — minSdk 24
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Флаг «приложение собирается с Google Play services»
        manifestPlaceholders["useGms"] = "true"
        manifestPlaceholders["appLabel"] = "VCContacts"
    }

    signingConfigs {
        // Конфигурация создаётся только при наличии key.properties: пустой
        // signingConfig ломал бы конфигурацию Gradle.
        if (hasReleaseSigning) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = keystoreProperties.getProperty("storeFile")
                    ?.let { rootProject.file(it) }
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        debug {
            // Debug-ключ Gradle (~/.android/debug.keystore) генерируется сам.
            signingConfig = signingConfigs.getByName("debug")
            // Отдельный package id: debug-сборка ставится рядом с release,
            // не требует её удаления и не трогает release-базу.
            applicationIdSuffix = ".debug"
            manifestPlaceholders["appLabel"] = "VCContacts debug"
        }
        release {
            // Release подписывается release-ключом, если он настроен.
            // Фолбэк на debug нужен только для локальной/Docker-сборки без
            // секретов; CI-release job без ключа падает ещё до сборки.
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                logger.warn(
                    "android/key.properties не найден: release будет " +
                        "подписан debug-ключом. Для релиза настройте " +
                        "android/key.properties и android/release.jks."
                )
                signingConfigs.getByName("debug")
            }
            // Правила R8: подавляем ссылки на опциональные классы ML Kit,
            // которых нет в latin-зависимости (см. proguard-rules.pro).
            proguardFiles.add(file("proguard-rules.pro"))
        }
    }

    flavorDimensions += "target"

    productFlavors {
        // Целевая сборка: Samsung S22 и новее (Google Play services на месте)
        create("samsung") {
            dimension = "target"
        }
        // Целевая сборка: Huawei без Google Play services.
        // On-device ML Kit (латиница, модель вшита в APK) работает без GMS,
        // поэтому базовая OCR функциональность сохраняется.
        create("huawei") {
            dimension = "target"
            applicationIdSuffix = ".huawei"
            manifestPlaceholders["useGms"] = "false"
        }
    }

    packagingOptions {
        resources {
            excludes += setOf(
                "META-INF/DEPENDENCIES",
                "META-INF/LICENSE*",
                "META-INF/NOTICE*",
                "META-INF/*.kotlin_module"
            )
        }
    }
}

flutter {
    source = "../.."
}
