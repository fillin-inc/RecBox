#!/usr/bin/env bash
# RecBox.app を組み立てて ad-hoc 署名する (docs/specs/recbox.md §14.2)。
#
# 使い方: scripts/build-app.sh
#   SWIFT_BUILD_FLAGS: swift build に追加で渡すフラグ (空白区切り)。
#     例: SWIFT_BUILD_FLAGS="--build-system native" scripts/build-app.sh
# 出力: .build/RecBox.app
set -euo pipefail

cd "$(dirname "$0")/.."

APP=".build/RecBox.app"

# 追加フラグは意図的に単語分割する。
read -r -a extra_flags <<<"${SWIFT_BUILD_FLAGS:-}"

# 古いファイルが残ってバンドルの署名と食い違わないよう、上書きではなく作り直す。
rm -rf "$APP"

swift build -c release ${extra_flags[@]+"${extra_flags[@]}"}
bin_path="$(swift build -c release ${extra_flags[@]+"${extra_flags[@]}"} --show-bin-path)"

version="$(sed -n 's/^let recboxVersion = "\(.*\)"$/\1/p' Sources/recbox/Version.swift)"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "error: Version.swift から recboxVersion を読み取れない (得られた値: '$version')" >&2
  exit 1
fi

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$bin_path/recbox" "$APP/Contents/MacOS/RecBox"
cp packaging/Info.plist "$APP/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$version" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$version" "$APP/Contents/Info.plist"
cp LICENSE "$APP/Contents/Resources/LICENSE"

codesign --force --sign - "$APP"

plutil -lint "$APP/Contents/Info.plist"
codesign --verify --strict --verbose=2 "$APP"

echo "built: $APP (version $version)"
