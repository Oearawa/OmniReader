#!/usr/bin/env bash
set -euo pipefail

SCOPE="all"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --scope) SCOPE="$2"; shift 2 ;;
    *) echo "Unknown arg: $1"; exit 1 ;;
  esac
done

run_shared() {
  echo "=== [VERIFY] Shared Contracts & Test Vectors ==="
  if [[ -f "shared/package.json" ]]; then
    (cd shared && npm test)
  else
    python3 -c "import json, glob; [json.load(open(f)) for f in glob.glob('shared/**/*.json', recursive=True)]"
    echo "JSON syntax check passed."
  fi
}

run_android() {
  echo "=== [VERIFY] Android (Kotlin/Compose) ==="
  if [[ -z "${JAVA_HOME:-}" ]]; then
    for jdk in "C:/Program Files/Java/jdk-21.0.12" "/c/Program Files/Java/jdk-21.0.12" "/cygdrive/c/Program Files/Java/jdk-21.0.12"; do
      if [[ -d "$jdk" ]]; then
        export JAVA_HOME="$jdk"
        break
      fi
    done
  fi
  if [[ -z "${ANDROID_HOME:-}" ]] && [[ -f "android/local.properties" ]]; then
    local sdk_from_props
    sdk_from_props="$(grep -E '^sdk\.dir=' android/local.properties | head -n 1 | cut -d'=' -f2- | tr -d '\r' | sed 's/\\:/:/g; s/\\\\/\//g')"
    if [[ -n "$sdk_from_props" ]] && [[ -d "$sdk_from_props" ]]; then
      export ANDROID_HOME="$sdk_from_props"
    fi
  fi
  if [[ -z "${ANDROID_HOME:-}" ]]; then
    for sdk_candidate in "${LOCALAPPDATA:-}/Android/Sdk" "$HOME/AppData/Local/Android/Sdk" "$HOME/Android/Sdk"; do
      if [[ -n "$sdk_candidate" ]] && [[ -d "$sdk_candidate" ]]; then
        export ANDROID_HOME="$sdk_candidate"
        break
      fi
    done
  fi

  if [[ -f "android/gradlew.bat" ]] && [[ "${OSTYPE:-}" == msys* || "${OSTYPE:-}" == cygwin* || "${OS:-}" == "Windows_NT" ]]; then
    local android_log
    android_log="$(mktemp)"
    (cd android && ./gradlew.bat testDebugUnitTest assembleDebug :app:assembleRelease --no-daemon) 2>&1 | tee "$android_log"
    if grep -q "BUILD FAILED" "$android_log"; then
      rm -f "$android_log"
      echo "ERROR: Android build or unit tests failed."
      exit 1
    fi
    rm -f "$android_log"
  elif [[ -x "android/gradlew" ]]; then
    (cd android && ./gradlew testDebugUnitTest assembleDebug :app:assembleRelease --no-daemon)
  else
    echo "ERROR: android/gradlew not found"; exit 1
  fi

  local release_apk="android/app/build/outputs/apk/release/app-release.apk"
  if [[ ! -f "$release_apk" ]]; then
    echo "ERROR: Signed release APK not found at $release_apk (unsigned release APK cannot be installed)."
    exit 1
  fi

  local apksigner_bin=""
  if [[ -n "${ANDROID_HOME:-}" ]] && [[ -d "$ANDROID_HOME/build-tools" ]]; then
    for candidate in "$ANDROID_HOME"/build-tools/*/apksigner.bat "$ANDROID_HOME"/build-tools/*/apksigner; do
      if [[ -f "$candidate" ]]; then
        apksigner_bin="$candidate"
      fi
    done
  fi

  if [[ -n "$apksigner_bin" ]]; then
    echo "=== [VERIFY] Verifying Android Release APK signature via apksigner ==="
    "$apksigner_bin" verify --print-certs "$release_apk"
  elif [[ -n "${JAVA_HOME:-}" ]] && [[ -x "$JAVA_HOME/bin/jarsigner" || -f "$JAVA_HOME/bin/jarsigner.exe" ]]; then
    echo "=== [VERIFY] Verifying Android Release APK signature via jarsigner ==="
    local jarsigner_bin="$JAVA_HOME/bin/jarsigner"
    [[ -f "$JAVA_HOME/bin/jarsigner.exe" ]] && jarsigner_bin="$JAVA_HOME/bin/jarsigner.exe"
    "$jarsigner_bin" -verify "$release_apk"
  else
    echo "ERROR: Neither apksigner nor jarsigner found to verify $release_apk"
    exit 1
  fi

  echo "=== [VERIFY] Checking Android Release DEX register ceiling (<200) ==="
  node harness/scripts/check_dex_registers.mjs --apk "$release_apk" --max-registers 200 --top 10
}

run_harmony() {
  echo "=== [VERIFY] HarmonyOS (ArkTS/API 26+) ==="
  if [[ ! -f "harmonyos/build-profile.json5" ]]; then
    echo "ERROR: harmonyos/build-profile.json5 not found"; exit 1
  fi

  local deveco_root=""
  for candidate in "C:/Program Files/Huawei/DevEco Studio" "/c/Program Files/Huawei/DevEco Studio" "/cygdrive/c/Program Files/Huawei/DevEco Studio"; do
    if [[ -d "$candidate" ]]; then
      deveco_root="$candidate"
      break
    fi
  done

  if [[ -z "${DEVECO_SDK_HOME:-}" ]] && [[ -n "$deveco_root" ]] && [[ -d "$deveco_root/sdk" ]]; then
    export DEVECO_SDK_HOME="C:/Program Files/Huawei/DevEco Studio/sdk"
  fi

  local hvigor_cmd="hvigorw"
  local ohpm_cmd="ohpm"
  if [[ "${OSTYPE:-}" == msys* || "${OSTYPE:-}" == cygwin* || "${OS:-}" == "Windows_NT" ]]; then
    if [[ -n "$deveco_root" ]]; then
      export PATH="$deveco_root/tools/node:$deveco_root/tools/ohpm/bin:$deveco_root/tools/hvigor/bin:$PATH"
      hvigor_cmd="$deveco_root/tools/hvigor/bin/hvigorw.bat"
      ohpm_cmd="$deveco_root/tools/ohpm/bin/ohpm.bat"
    fi
  fi

  (
    cd harmonyos
    if [[ ! -d "oh_modules" ]]; then
      "$ohpm_cmd" install --all
    fi

    local test_log
    test_log="$(mktemp)"
    trap 'rm -f "$test_log"' EXIT

    "$hvigor_cmd" test --mode module -p module=core_model,core_sync,engine_reader,entry --no-daemon 2>&1 | tee "$test_log"
    if grep -q "hvigor ERROR" "$test_log"; then
      echo "ERROR: HarmonyOS unit tests reported hvigor ERROR failures."
      exit 1
    fi
    for res_file in core_model core_sync engine_reader entry; do
      local txt="$res_file/.test/default/intermediates/test/coverage_data/test_result.txt"
      if [[ -f "$txt" ]] && grep -q "result=Failure" "$txt"; then
        echo "ERROR: HarmonyOS Hypium test failure detected in $txt"
        cat "$txt"
        exit 1
      fi
    done

    "$hvigor_cmd" assembleHap --mode module -p product=default --no-daemon
  )
}

case "$SCOPE" in
  shared)
    run_shared
    ;;
  android)
    run_shared
    run_android
    ;;
  harmony)
    run_shared
    run_harmony
    ;;
  all)
    run_shared
    run_android
    run_harmony
    ;;
  *)
    echo "Invalid scope: $SCOPE"
    exit 1
    ;;
esac

echo "=== [PASS] Verification succeeded for scope: $SCOPE ==="
