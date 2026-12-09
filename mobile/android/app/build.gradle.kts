import java.io.FileInputStream
import java.net.URI
import java.security.MessageDigest
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) {
        load(FileInputStream(keystorePropertiesFile))
    }
}

val victoriaModelName = "vosk-model-small-es-0.42.zip"
val victoriaModelHash = "09b239888f633ef2f0b4e09736e3d9936acfd810bc65d53fad45261762c6511f"
val victoriaAssets = layout.buildDirectory.dir("generated/victoriaAssets")
val prepareVictoriaModel by tasks.registering {
    val output = victoriaAssets.map { it.file(victoriaModelName) }
    inputs.property("sha256", victoriaModelHash)
    outputs.file(output)
    doLast {
        val asset = output.get().asFile
        asset.parentFile.mkdirs()
        val cached = rootProject.projectDir.resolve("../build/$victoriaModelName")
        val staged = asset.resolveSibling("$victoriaModelName.part")
        if (cached.isFile) {
            cached.copyTo(staged, overwrite = true)
        } else {
            val connection = URI("https://alphacephei.com/vosk/models/$victoriaModelName").toURL()
                .openConnection()
            connection.connectTimeout = 15000
            connection.readTimeout = 30000
            connection.getInputStream().use { input ->
                staged.outputStream().use { input.copyTo(it) }
            }
        }
        val sha256 = MessageDigest.getInstance("SHA-256")
        staged.inputStream().use { input ->
            val buffer = ByteArray(64 * 1024)
            generateSequence { input.read(buffer).takeIf { it >= 0 } }
                .forEach { sha256.update(buffer, 0, it) }
        }
        check(sha256.digest().joinToString("") { "%02x".format(it) } == victoriaModelHash) {
            "La descarga del modelo de Victoria no coincide con el SHA-256 esperado."
        }
        staged.copyTo(asset, overwrite = true)
        staged.delete()
    }
}

android {
    namespace = "com.auramind.auramind_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion
    sourceSets.getByName("main").assets.srcDir(victoriaAssets.get().asFile)

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.auramind.auramind_mobile"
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
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            // Usa android/key.properties en producción; debug solo si no existe keystore local.
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

tasks.named("preBuild").configure { dependsOn(prepareVictoriaModel) }

dependencies {
    implementation("com.alphacephei:vosk-android:0.3.75@aar")
    implementation("net.java.dev.jna:jna:5.18.1@aar")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
