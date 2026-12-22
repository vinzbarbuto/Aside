# SwiftUI in the 27 SDK uses macros that ship only with Xcode. With just the Command Line Tools, a 26 SDK is needed.
if ! xcodebuild -version >/dev/null 2>&1 && [ -z "${SDKROOT:-}" ]; then
    sdk=$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26*.sdk 2>/dev/null | sort -V | tail -1)
    [ -n "$sdk" ] && export SDKROOT="$sdk"
fi
