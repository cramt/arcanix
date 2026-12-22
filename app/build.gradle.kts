import java.util.Properties

// The app: builds the phone config with the Magisk module, and opens the config folder.
plugins {
    id("com.android.application")
}

// The version is the Magisk module's (module/module.prop), so the app and the module it comes in never differ.
val moduleProp = Properties().apply { rootProject.file("module/module.prop").inputStream().use { load(it) } }

// A release is signed with Arcanix's key when the build has it (ARCANIX_KEYSTORE: the keystore's path, and its
// password in ARCANIX_KEYSTORE_PASSWORD; the release workflow's secrets), so every release can update the last.
val releaseKeystore = System.getenv("ARCANIX_KEYSTORE")?.takeIf { it.isNotEmpty() }?.let { file(it) }

android {
    namespace = "dev.arcanix.manager"
    compileSdk = 36

    defaultConfig {
        applicationId = "dev.arcanix.manager"
        minSdk = 30
        targetSdk = 36
        versionCode = moduleProp.getProperty("versionCode").toInt()
        versionName = moduleProp.getProperty("version")
    }

    signingConfigs {
        if (releaseKeystore != null) {
            create("release") {
                storeFile = releaseKeystore
                storePassword = System.getenv("ARCANIX_KEYSTORE_PASSWORD")
                keyAlias = "arcanix"
                keyPassword = System.getenv("ARCANIX_KEYSTORE_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            if (releaseKeystore != null) signingConfig = signingConfigs.getByName("release")
        }
    }

    // DAVx⁵'s synctools needs it (ical4j uses java.time and java.nio beyond what every Android has).
    compileOptions {
        isCoreLibraryDesugaringEnabled = true
    }

    packaging {
        resources {
            // The licenses and notices that the sync libraries all carry at the same place (see NOTICE).
            excludes += listOf("META-INF/DEPENDENCIES", "META-INF/LICENSE*", "META-INF/NOTICE*", "META-INF/*.md", "LICENSE", "META-INF/INDEX.LIST")
        }
    }
}

dependencies {
    // The terminal: Termux's emulator and view.
    implementation(project(":terminal-view"))
    // CalDAV/CardDAV (services.caldav), as DAVx⁵ syncs: its synctools (iCalendar and vCard to Android's calendar,
    // contacts and tasks, and back) and dav4jvm (WebDAV over Ktor, with OkHttp under it), whose sync code waits on
    // coroutines.
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.11.0")
    implementation(project(":synctools"))
    implementation(project(":dav4jvm"))
    implementation("io.ktor:ktor-client-core:3.5.2")
    implementation("io.ktor:ktor-client-okhttp:3.5.2")
    implementation("io.ktor:ktor-client-auth:3.5.2")
    implementation("io.ktor:ktor-client-encoding:3.5.2")
    implementation("com.google.guava:guava:33.7.2-android")
    implementation("androidx.core:core-ktx:1.17.0")
    implementation("commons-codec:commons-codec") { version { strictly("1.17.1") } }
    implementation("org.apache.commons:commons-lang3") { version { strictly("3.15.0") } }
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs_nio:2.1.5")
}
