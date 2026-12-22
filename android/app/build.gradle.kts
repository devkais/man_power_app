import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Firma propia de KAIS: datos en android/key.properties (fuera de Git).
// Sin ese archivo, una compilación release se detiene con error: nunca se
// publica una versión firmada con la clave de depuración.
val firmaKais = rootProject.file("key.properties")
val propiedadesFirma = Properties().apply {
    if (firmaKais.exists()) firmaKais.inputStream().use { load(it) }
}

android {
    namespace = "com.kais.man_power_app"
    // flutter_local_notifications requiere compilar contra la API 37.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Requerido por flutter_local_notifications.
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "com.kais.man_power_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // --dart-define llega a Gradle como `dart-defines` (base64, separado
        // por comas). Se reutiliza para el número de proyecto de Google Cloud.
        val dartDefines = (project.findProperty("dart-defines") as String?)
            ?.split(",")
            ?.filter { it.isNotBlank() }
            ?.mapNotNull {
                val par = String(Base64.getDecoder().decode(it), Charsets.UTF_8)
                val i = par.indexOf('=')
                if (i > 0) par.substring(0, i) to par.substring(i + 1) else null
            }
            ?.toMap()
            ?: emptyMap()
        manifestPlaceholders["googleCloudProjectNumber"] =
            dartDefines["GOOGLE_CLOUD_PROJECT_NUMBER"]?.trim() ?: ""
    }

    signingConfigs {
        if (firmaKais.exists()) {
            create("release") {
                keyAlias = propiedadesFirma.getProperty("keyAlias")
                keyPassword = propiedadesFirma.getProperty("keyPassword")
                storeFile = file(propiedadesFirma.getProperty("storeFile"))
                storePassword = propiedadesFirma.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            // Sin key.properties se deja la de depuración solo para que Gradle
            // pueda configurar el proyecto; la tarea release falla abajo.
            signingConfig = if (firmaKais.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

gradle.taskGraph.whenReady {
    val compilaRelease = allTasks.any {
        it.project == project && it.name.contains("Release")
    }
    if (compilaRelease && !firmaKais.exists()) {
        throw GradleException(
            "Falta android/key.properties: la versión release debe firmarse " +
                "con la clave de KAIS (ver android/app/build.gradle.kts).",
        )
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // FileProvider del actualizador.
    implementation("androidx.core:core-ktx:1.13.1")
    // Temas AppCompat, que pide el diálogo biométrico (`local_auth`).
    implementation("androidx.appcompat:appcompat:1.7.0")
    // Play Integrity (petición estándar) para la marcación.
    implementation("com.google.android.play:integrity:1.4.0")
}
