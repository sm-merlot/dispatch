#!/usr/bin/env python3
"""Sets the app's display name and bundle id in every place that holds them.

    scripts/rename.py "Display Name" com.example.id

The Dart package ("client") and the server do not carry the name. The Go
module path and the GitHub repo are renamed by hand, if at all.
"""
import pathlib
import re
import sys

if len(sys.argv) != 3 or not re.fullmatch(r"[A-Za-z][\w-]*(\.[A-Za-z][\w-]*)+", sys.argv[2]):
    sys.exit(__doc__)
name, bundle = sys.argv[1:]
if re.search(r"[\"'\\<>&$]", name):
    sys.exit("the name can't hold quotes, backslashes, $ or XML characters")
android_id = bundle.replace("-", "_")
app = pathlib.Path(__file__).resolve().parent.parent / "app"


def sub(path, *rules):
    f = app / path
    text = f.read_text()
    for pattern, new in rules:
        text, n = re.subn(pattern, lambda m: m.expand(new), text, flags=re.M)
        if not n:
            sys.exit(f"{path}: nothing matches {pattern}")
    f.write_text(text)


sub("lib/app_name.dart", (r"^const appName = .*$", f"const appName = '{name}';"))
sub("ios/Runner/Info.plist",
    (r"(<key>CFBundleDisplayName</key>\s*<string>)[^<]*", rf"\g<1>{name}"),
    (r"(<key>CFBundleName</key>\s*<string>)[^<]*", rf"\g<1>{name}"))
sub("macos/Runner/Configs/AppInfo.xcconfig",
    (r"^PRODUCT_NAME = .*$", f"PRODUCT_NAME = {name}"),
    (r"^PRODUCT_BUNDLE_IDENTIFIER = .*$", f"PRODUCT_BUNDLE_IDENTIFIER = {bundle}"))
for p in ("ios", "macos"):
    sub(f"{p}/Runner.xcodeproj/project.pbxproj",
        (r"PRODUCT_BUNDLE_IDENTIFIER = [\w.-]+?(\.RunnerTests|\.share)?;", rf"PRODUCT_BUNDLE_IDENTIFIER = {bundle}\g<1>;"))
# The .app's file name, which follows PRODUCT_NAME.
sub("macos/Runner.xcodeproj/project.pbxproj",
    (r'(/\* )[^*/]+\.app( \*/)', rf"\g<1>{name}.app\g<2>"),
    (r'path = "?[^";]+\.app"?;', f'path = "{name}.app";'),
    (r'(TEST_HOST = "\$\(BUILT_PRODUCTS_DIR\)/)[^"]*";',
     rf'\g<1>{name}.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/{name}";'))
sub("macos/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme",
    (r'BuildableName = "[^"]+\.app"', f'BuildableName = "{name}.app"'))
sub("apple/Share/Info.plist", (r"(<key>CFBundleDisplayName</key>\s*<string>)[^<]*", rf"\g<1>{name}"))
sub("ios/ExportOptions.plist", (r"<key>[\w.-]+?(\.share)?</key>(\s*<string>Dispatch )", rf"<key>{bundle}\g<1></key>\g<2>"))
for p in ("ios/Runner/Runner", "macos/Runner/Release", "apple/Share/iOS", "apple/Share/macOS"):
    sub(f"{p}.entitlements", (r"<string>group\.[^<]*", f"<string>group.{bundle}"))
sub("android/app/src/main/AndroidManifest.xml", (r'android:label="[^"]*"', f'android:label="{name}"'))
sub("android/app/build.gradle.kts", (r'applicationId = "[^"]*"', f'applicationId = "{android_id}"'))
print(f"{name} ({bundle})")
