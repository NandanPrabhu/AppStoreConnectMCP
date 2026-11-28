#!/bin/zsh
# Workaround for this machine: the Command Line Tools clang doesn't find libc++ headers,
# and the swiftly 6.3 toolchain doesn't match the macOS 27 SDK. Use the system Swift
# and pass the libc++ include path explicitly. On a normal Xcode setup, `swift build` is enough.
SDK=$(xcrun --show-sdk-path)
SDKROOT=$SDK exec /usr/bin/swift build --build-system native \
  -Xcxx -isystem -Xcxx "$SDK/usr/include/c++/v1" "$@"
