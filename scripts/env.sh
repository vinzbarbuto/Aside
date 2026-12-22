# SwiftUI dell'SDK 27 usa macro distribuite solo con Xcode. Con i soli Command Line Tools serve un SDK 26.
if ! xcodebuild -version >/dev/null 2>&1 && [ -z "${SDKROOT:-}" ]; then
    sdk=$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26*.sdk 2>/dev/null | sort -V | tail -1)
    [ -n "$sdk" ] && export SDKROOT="$sdk"
fi
