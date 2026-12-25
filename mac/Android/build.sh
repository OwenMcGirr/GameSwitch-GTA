#!/bin/zsh
set -eu
cd "${0:A:h}/.."
: "${JAVA_HOME:?Set JAVA_HOME to JDK 17}"
sdk="${ANDROID_HOME:?Set ANDROID_HOME to the Android SDK}"
bt="$sdk/build-tools/${GS_BUILD_TOOLS:-36.0.0}"
jar="$sdk/platforms/android-${GS_API:-36}/android.jar"
export PATH="$JAVA_HOME/bin:$bt:$PATH"
mkdir -p build/android/classes
aapt2 link -I "$jar" --manifest Android/AndroidManifest.xml -o build/android/base.apk
javac --release 8 -classpath "$jar" -d build/android/classes Android/SwitchActivity.java
cd build/android
d8 --min-api 28 --lib "$jar" --output . classes/app/gameswitch/f1/*.class
zip -q base.apk classes.dex
zipalign -f 4 base.apk aligned.apk
# Local development signing only. Never distribute the generated key.
key="${GS_DEBUG_KEYSTORE:-$HOME/.android/gameswitch-learning-debug.keystore}"
if [[ ! -f "$key" ]]; then
    mkdir -p "${key:h}"
    keytool -genkeypair -keystore "$key" -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug" -storepass android -keypass android
fi
apksigner sign --ks "$key" --ks-pass pass:android --out GameSwitchF1.apk aligned.apk
apksigner verify GameSwitchF1.apk
aapt dump permissions GameSwitchF1.apk
