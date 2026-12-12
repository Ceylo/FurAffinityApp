import java.util.Properties

plugins {
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.android.application)
    id("skip-build-plugin")
    id("io.sentry.android.gradle") version "6.27.0"
}

skip {
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.fromTarget(libs.versions.jvm.get().toString())
    }
}

dependencies {
    // `FAHttpClient`/`FAHttpBridge`/`FAImageFetchBridge` use okhttp and okio directly.
    // SkipUI still pulls coil in for its own `AsyncImage`; this module no longer rides
    // on it. Versions are what the classpath already resolves (SkipFoundation's
    // okhttp-bom) — a higher pin would drag coil's okhttp onto a different version.
    implementation("com.squareup.okhttp3:okhttp:5.3.2")
    implementation("com.squareup.okio:okio:3.16.4")
    // Explicit rather than the plugin's autoInstallation, which would also add its
    // OkHttp/Compose/Fragment integrations. See docs/crash-reporting.md.
    implementation("io.sentry:sentry-android-core:8.64.0")
    implementation("io.sentry:sentry-android-ndk:8.64.0")
    // FAAnalyticsBridge.kt: the Android side of iOS's AmplitudeSwift.
    implementation("com.amplitude:analytics-android:1.37.1")
    // FAAudioPlaybackService/FAAudioBridge: music playback, the counterpart of iOS's
    // AVPlayer + MPNowPlayingInfoCenter. The OkHttp data source streams on FAHttpClient.
    implementation("androidx.media3:media3-exoplayer:1.11.1")
    implementation("androidx.media3:media3-session:1.11.1")
    implementation("androidx.media3:media3-datasource-okhttp:1.11.1")
    // FAPDFTextBridge.kt: story PDFs for the shared reflow.
    implementation("com.tom-roush:pdfbox-android:2.0.27.0")
}

// Symbol and mapping uploads happen only when SENTRY_AUTH_TOKEN is set (release and
// profile builds), so a debug build or a CI configure never needs it. A release
// without its uploaded .so files and R8 mapping can't be symbolicated — see
// Scripts/Android/build-release-apk.sh, which insists on the token.
val sentryUploads = System.getenv("SENTRY_AUTH_TOKEN").isNullOrEmpty().not()

sentry {
    org = "ceylo"
    projectName = "ceylo-furaffinity-app"
    authToken = System.getenv("SENTRY_AUTH_TOKEN")
    ignoredBuildTypes = setOf("debug")

    autoInstallation { enabled = false }
    tracingInstrumentation { enabled = false }
    includeDependenciesReport = false
    telemetry = false

    includeProguardMapping = true
    autoUploadProguardMapping = sentryUploads
    // The unstripped Swift .so files from merged_native_libs; their GNU BuildID
    // survives stripping, so they match crashes in the shipped APK.
    uploadNativeSymbols = sentryUploads
    includeNativeSources = true
    // Kotlin source lines in the report, as native sources are above.
    includeSourceContext = sentryUploads
}

// One installable per git worktree, so every branch can sit on the same emulator
// instead of overwriting the previous one. `rootDir` is Android/, so its parent is
// the worktree root; applicationId segments allow only [A-Za-z0-9_].
val worktree = rootDir.parentFile.name
val worktreeId = worktree.replace(Regex("[^A-Za-z0-9_]"), "_")

android {
    namespace = group as String
    compileSdk = libs.versions.android.sdk.compile.get().toInt()
    compileOptions {
        sourceCompatibility = JavaVersion.toVersion(libs.versions.jvm.get())
        targetCompatibility = JavaVersion.toVersion(libs.versions.jvm.get())
    }
    packaging {
        jniLibs {
            // AGP strips every variant's .so (given an NDK, see docs/releasing.md),
            // debug included, and LLDB reads symbols from the installed APK. Only
            // Scripts/Android/debug.sh passes -PfaDebugSymbols: symbols roughly double
            // each library, in each of the debug APK's three ABIs.
            // See docs/build-and-run.md § Attaching a Swift debugger.
            if (providers.gradleProperty("faDebugSymbols").isPresent) {
                keepDebugSymbols += setOf(
                    "**/libFurAffinityUI.so",
                    "**/libFAKit.so",
                    "**/libFALogging.so",
                )
            }
        }
    }

    defaultConfig {
        minSdk = libs.versions.android.sdk.min.get().toInt()
        targetSdk = 36
        // skip.tools.skip-build-plugin will automatically use Skip.env properties for:
        // applicationId = ANDROID_APPLICATION_ID ?? PRODUCT_BUNDLE_IDENTIFIER
        // versionCode = CURRENT_PROJECT_VERSION
        // versionName = MARKETING_VERSION

        // The launcher label. Skip's template used ${PRODUCT_NAME}, which has to stay
        // equal to the Swift module name (FurAffinityUI) and so can't be the app's name.
        resValue("string", "app_name", "Fur Affinity")

        // The short hash of HEAD, sent as every crash report's `commit` tag; empty when
        // git can't answer. No -dirty suffix: every shipped build is dirty on purpose.
        val commit = providers.exec {
            commandLine("git", "rev-parse", "--short", "HEAD")
            workingDir = rootDir
            isIgnoreExitValue = true
        }.standardOutput.asText.get().trim()
        buildConfigField("String", "GIT_COMMIT", "\"$commit\"")
    }

    buildFeatures {
        buildConfig = true
        // AGP 9 defaults this off, and resValue(…) without it is a configuration error.
        resValues = true
    }

    lint {
        disable.add("Instantiatable")
        disable.add("MissingPermission")
    }

    dependenciesInfo {
        includeInApk = false
        includeInBundle = false
    }

    // default signing configuration tries to load from keystore.properties
    // see: https://skip.dev/docs/deployment/#export-signing
    signingConfigs {
        val keystorePropertiesFile = file("keystore.properties")
        create("release") {
            if (keystorePropertiesFile.isFile) {
                val keystoreProperties = Properties()
                keystoreProperties.load(keystorePropertiesFile.inputStream())
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            } else {
                // Skip's template falls back to the debug key here. That fallback is
                // kept only so the project still configures without a keystore — the
                // taskGraph check below fails any release build that would actually
                // use it. Shipping a debug-signed APK is unrecoverable: every user who
                // installed it has to uninstall before they can take a real update.
                keyAlias = signingConfigs.getByName("debug").keyAlias
                keyPassword = signingConfigs.getByName("debug").keyPassword
                storeFile = signingConfigs.getByName("debug").storeFile
                storePassword = signingConfigs.getByName("debug").storePassword
            }
        }
    }

    buildTypes {
        debug {
            // Distinct id, launcher label and data dir per worktree; release untouched.
            applicationIdSuffix = ".$worktreeId"
            resValue("string", "app_name", worktree)
        }

        release {
            // A universal APK is 249 MB, and three ABIs of the Swift runtime are all
            // but ~18 MB of it. arm64-v8a covers every Android 9+ phone worth sending
            // this to (and the Apple-silicon emulator); debug keeps every ABI so any
            // emulator still works.
            ndk { abiFilters += "arm64-v8a" }
            signingConfig = signingConfigs.findByName("release")
            isMinifyEnabled = true
            isShrinkResources = true
            isDebuggable = false // can be set to true for debugging release build, but needs to be false when uploading to store
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }

        // Release code, measurable: installs over this worktree's debug app (same id,
        // same key) so its login and Cloudflare clearance survive, and stays
        // profileable for simpleperf/Perfetto. See docs/profiling.md.
        create("profile") {
            initWith(getByName("release"))
            if (System.getenv("SKIP_EXPORT_ARCHS") == "x86_64") {
                ndk {
                    abiFilters.clear()
                    abiFilters += "x86_64"
                }
            }
            applicationIdSuffix = ".$worktreeId"
            resValue("string", "app_name", worktree)
            signingConfig = signingConfigs.getByName("debug")
            isDebuggable = false
            isProfileable = true
            // Skip's generated library modules only have debug and release variants.
            matchingFallbacks += listOf("release")
            // Readable Kotlin frames in CPU profiles.
            proguardFiles("proguard-rules-profile.pro")
        }
    }
}

dependencies {
    // Composables as trace sections, with `Scripts/Android/profile.sh trace --compose`.
    // Pinned to the Compose runtime the classpath already resolves.
    "profileImplementation"("androidx.compose.runtime:runtime-tracing:1.12.1")
    "profileImplementation"("androidx.tracing:tracing-perfetto-binary:1.0.1")
}

// Turn the silent debug-key fallback above into a build failure, so a release build
// can never quietly produce a debug-signed APK and exit 0. `preReleaseBuild` fails
// fast; the `package*Release` tasks are the ones that actually sign, and are the
// backstop for any path that skips it. The debug variant is untouched, and merely
// configuring the project without a keystore stays fine.
tasks.configureEach {
    val signsRelease = name == "preReleaseBuild" ||
        (name.startsWith("package") && name.endsWith("Release"))
    if (!signsRelease) return@configureEach
    doFirst {
        if (!file("keystore.properties").isFile) {
            throw GradleException(
                "$path would sign with the DEBUG key: Android/app/keystore.properties is missing. " +
                    "See Android/docs/releasing.md § Release signing."
            )
        }
    }
}

// The offline demo's bundled images (FurAffinity/Resources/Demo) serve only the debug
// "Continue offline" buttons, which a non-debuggable build never shows.
androidComponents {
    onVariants { variant ->
        if (variant.buildType != "debug") variant.androidResources.ignoreAssetsPatterns.add("<dir>Demo")
    }
}
