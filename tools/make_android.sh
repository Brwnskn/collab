#!/usr/bin/env bash
# Makes the Android project. Run it from the app folder. It is made fresh for every build, so nothing in app/android is kept.
# For Google Play, run get_voice.sh and make_packs.sh after this, and then "flutter build appbundle".
# STORE_BUILD=1 leaves out ".test", so the store version and a test copy can sit side by side on one phone.
# A store version is signed with Carl's own private key, from four settings that are never in this repository:
# ANDROID_RELEASE_STORE_FILE (the whole path), ANDROID_RELEASE_STORE_PASSWORD, ANDROID_RELEASE_KEY_ALIAS, ANDROID_RELEASE_KEY_PASSWORD.
set -euo pipefail
own=platform/android
flutter create --platforms=android --org com.bsquared --project-name collabrater .
main=android/app/src/main
cp "$own/AndroidManifest.xml" "$main/AndroidManifest.xml"
find "$main/kotlin" -name MainActivity.kt -execdir cp "$PWD/$own/kotlin/MainActivity.kt" "$PWD/$own/kotlin/Ear.kt" "$PWD/$own/kotlin/Packs.kt" "$PWD/$own/kotlin/Away.kt" . \;
cp -r "$own/res/." "$main/res/"
mkdir -p android/app/src/androidTest/java/com/bsquared/collabrater
cp "$own/MainActivityTest.java" android/app/src/androidTest/java/com/bsquared/collabrater/
cp "$own/test-key.jks" android/app/test-key.jks
cat >> android/app/build.gradle.kts <<'END'

// The same test key every time, so a newer test copy installs over an older one.
// It is only for test copies. The stores need a private key that is never in this repository.
android {
    signingConfigs.getByName("debug") {
        storeFile = file("test-key.jks")
        storePassword = "collabrater-test"
        keyAlias = "test"
        keyPassword = "collabrater-test"
    }
    // Android 9 and newer, as Carl decided on Dec 28, 2026.
    defaultConfig.minSdk = 28
    defaultConfig.testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    val isStoreBuild = System.getenv("STORE_BUILD") == "1"
    if (!isStoreBuild) {
        defaultConfig.applicationIdSuffix = ".test"
    } else {
        val storeFilePath = System.getenv("ANDROID_RELEASE_STORE_FILE") ?: ""
        val storePass = System.getenv("ANDROID_RELEASE_STORE_PASSWORD") ?: ""
        val keyAlias = System.getenv("ANDROID_RELEASE_KEY_ALIAS") ?: ""
        val keyPass = System.getenv("ANDROID_RELEASE_KEY_PASSWORD") ?: ""
        if (storeFilePath.isBlank() || storePass.isBlank() || keyAlias.isBlank() || keyPass.isBlank()) {
            throw GradleException("STORE_BUILD=1 requires ANDROID_RELEASE_STORE_FILE, ANDROID_RELEASE_STORE_PASSWORD, ANDROID_RELEASE_KEY_ALIAS, and ANDROID_RELEASE_KEY_PASSWORD")
        }
        // Everyone can read the test key, so anyone could sign a false update with it.
        if (file(storeFilePath).name == "test-key.jks") throw GradleException("STORE_BUILD=1 cannot use the public test key")
        signingConfigs.create("release") {
            storeFile = file(storeFilePath)
            storePassword = storePass
            this.keyAlias = keyAlias
            keyPassword = keyPass
        }
        buildTypes.getByName("release").signingConfig = signingConfigs.getByName("release")
    }
    // Android's code-style checker crashes on a comment in the camera add-on ("this is a bug in lint").
    // The app's own checks and the tests on two phones still run. Try taking this out after a newer Android build tool.
    lint { checkReleaseBuilds = false }
}

// Brings the voices from Google Play, see Packs.kt. A copy with all voices inside never uses it.
dependencies { implementation("com.google.android.play:asset-delivery:2.3.0") }

// Lets Google's Test Lab press the buttons on its real phones. None of this goes into the app itself.
dependencies {
    androidTestImplementation("junit:junit:4.13.2")
    androidTestImplementation("androidx.test:runner:1.6.2")
    androidTestImplementation("androidx.test:rules:1.6.1")
}
// Flutter's own test helper asks for older ones, and Android wants the app and its test to agree.
configurations.configureEach {
    resolutionStrategy.force("junit:junit:4.13.2", "androidx.test:runner:1.6.2", "androidx.test:rules:1.6.1", "androidx.test:monitor:1.7.2")
}
END
# The build asks for more memory than GitHub's machine has.
# perl, because sed works differently on a Mac.
perl -pi -e 's/-Xmx[0-9]*[GgMm]/-Xmx3G/; s/MaxMetaspaceSize=[0-9]*[GgMm]/MaxMetaspaceSize=1G/' android/gradle.properties
# Phones do not come with these fonts, so open look-alikes go into the Android copy.
# pubspec.yaml ends with its own list of fonts, and these go on that list.
{
  while IFS='|' read -r family file; do
    printf '    - family: %s\n      fonts:\n' "$family"
    printf '        - asset: %s/fonts/%s.ttf\n' "$own" "$file"
    printf '        - {asset: %s/fonts/%s-bold.ttf, weight: 700}\n' "$own" "$file"
    printf '        - {asset: %s/fonts/%s-italic.ttf, style: italic}\n' "$own" "$file"
    printf '        - {asset: %s/fonts/%s-bolditalic.ttf, weight: 700, style: italic}\n' "$own" "$file"
  done <<'END'
Arial|arial
Calibri|calibri
Georgia|georgia
Times New Roman|times
Verdana|verdana
Courier New|courier
END
} >> pubspec.yaml
own="$own" perl -pi -e 's|^(    - assets/opening\.png)$|$1\n    - $ENV{own}/fonts/LICENSES.txt|' pubspec.yaml
