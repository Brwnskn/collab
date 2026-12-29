#!/usr/bin/env bash
# Makes the Android project. Run it from the app folder. It is made fresh for every build, so nothing in app/android is kept.
# STORE_BUILD=1 leaves out ".test", so the store version and a test copy can sit side by side on one phone.
set -euo pipefail
own=platform/android
flutter create --platforms=android --org com.bsquared --project-name collabrater .
main=android/app/src/main
cp "$own/AndroidManifest.xml" "$main/AndroidManifest.xml"
find "$main/kotlin" -name MainActivity.kt -execdir cp "$PWD/$own/kotlin/MainActivity.kt" "$PWD/$own/kotlin/Ear.kt" . \;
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
    if (System.getenv("STORE_BUILD") == null) defaultConfig.applicationIdSuffix = ".test"
    // Android's code-style checker crashes on a comment in the camera add-on ("this is a bug in lint").
    // The app's own checks and the tests on two phones still run. Try taking this out after a newer Android build tool.
    lint { checkReleaseBuilds = false }
}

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
