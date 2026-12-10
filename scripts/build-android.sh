#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ANDROID_DIR="${ROOT_DIR}/android"
BUILD_TYPE="${1:-debug}" # debug | release
APP_VERSION="$(tr -d '[:space:]' < "${ANDROID_DIR}/VERSION" 2>/dev/null || echo "0.1.0-alpha.1")"
export WIPA_ANDROID_VERSION_CODE="${WIPA_ANDROID_VERSION_CODE:-$(date +%y%m%d%H%M)}"

# Clear legacy JAVA_OPTS (e.g., --add-modules java.se.ee) incompatible with JDK 17+
unset JAVA_OPTS
if [ -z "${JAVA_HOME:-}" ] && [ -d "/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home" ]; then
  export JAVA_HOME="/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home"
fi

if [ -z "${ANDROID_HOME:-}" ] && [ -d "${HOME}/Library/Android/sdk" ]; then
  export ANDROID_HOME="${HOME}/Library/Android/sdk"
fi

if [ -z "${ANDROID_HOME:-}" ] || [ ! -d "${ANDROID_HOME}" ]; then
  echo "Error: Android SDK not found."
  echo "Install Android Studio (or 'brew install --cask android-commandlinetools') and set ANDROID_HOME."
  exit 1
fi

cd "${ANDROID_DIR}"

if [ -x "./gradlew" ]; then
  GRADLE_CMD="./gradlew"
elif command -v gradle >/dev/null 2>&1; then
  GRADLE_CMD="gradle"
else
  echo "Error: Neither ./gradlew nor 'gradle' found. Open android/ in Android Studio or install Gradle."
  exit 1
fi

TASK="assembleDebug"
if [ "${BUILD_TYPE}" = "release" ]; then
  TASK="assembleRelease"
fi

echo "==> Building Wipa Android v${APP_VERSION} (${BUILD_TYPE})..."
"${GRADLE_CMD}" "${TASK}"

APK_PATH="${ANDROID_DIR}/app/build/outputs/apk/${BUILD_TYPE}"
echo "==> Done! APK output directory: ${APK_PATH}"
