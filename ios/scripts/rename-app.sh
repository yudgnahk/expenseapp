#!/usr/bin/env bash
# Renames the placeholder app once the real name is chosen (plan: by week 6).
#   scripts/rename-app.sh "Tên App" com.yourname.tenapp
# Changes the display name, bundle id and App Group. The Xcode target and
# Swift type names stay ExpenseApp: users never see them.
set -euo pipefail
cd "$(dirname "$0")/.."
name=${1:?display name}
bundle=${2:?bundle id, e.g. com.yourname.app}
[[ "$bundle" =~ ^[a-zA-Z0-9.-]+$ ]] || { echo "bad bundle id" >&2; exit 1; }
python3 - "$name" "$bundle" <<'PY'
import json, re, sys
name, bundle = sys.argv[1], sys.argv[2]
p = "Config/Base.xcconfig"
s = open(p, encoding="utf-8").read()
s = re.sub(r"^APP_DISPLAY_NAME = .*$", f"APP_DISPLAY_NAME = {name}", s, flags=re.M)
s = re.sub(r"^APP_BUNDLE_ID = .*$", f"APP_BUNDLE_ID = {bundle}", s, flags=re.M)
s = re.sub(r"^APP_GROUP_ID = .*$", f"APP_GROUP_ID = group.{bundle}", s, flags=re.M)
open(p, "w", encoding="utf-8").write(s)
p = "App/Resources/InfoPlist.xcstrings"
cat = json.load(open(p, encoding="utf-8"))
for loc in cat["strings"]["CFBundleDisplayName"]["localizations"].values():
    loc["stringUnit"]["value"] = name
json.dump(cat, open(p, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
PY
echo "Renamed to '$name' ($bundle). Also set APPLE_BUNDLE_ID=$bundle for the backend and update the App ID in the Apple Developer portal.
The shared shortcuts carry the old name and bundle id: make their iCloud links again (docs/huong-dan-tu-dong-ghi.md)."
