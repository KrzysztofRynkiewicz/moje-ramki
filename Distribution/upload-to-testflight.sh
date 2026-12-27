#!/bin/bash
# Archives the app, signs it and uploads it to TestFlight for internal testing
# only. The app record must already exist in App Store Connect.
#
#   APPLE_TEAM_ID      the ten-character team ID
#   ASC_KEY_ID         App Store Connect API key ID
#   ASC_ISSUER_ID      App Store Connect API issuer ID
#   ASC_KEY_PATH       path to the AuthKey_*.p8 file, kept outside this folder
#   BUNDLE_ID          optional, defaults to com.example.mojeramki.app
set -euo pipefail
cd "$(dirname "$0")/.."

: "${APPLE_TEAM_ID:?is not set}" "${ASC_KEY_ID:?is not set}" "${ASC_ISSUER_ID:?is not set}" "${ASC_KEY_PATH:?is not set}"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Signing happens only on export, with a certificate Apple keeps. Signing the
# archive too would create a development certificate on every new Mac.
xcodebuild archive -project MojeRamki.xcodeproj -scheme MojeRamki \
    -destination generic/platform=iOS -archivePath "$work/MojeRamki.xcarchive" \
    DEVELOPMENT_TEAM="$APPLE_TEAM_ID" ${BUNDLE_ID:+APP_BUNDLE_ID="$BUNDLE_ID"} CODE_SIGNING_ALLOWED=NO

cp Distribution/ExportOptions.plist "$work/options.plist"
plutil -insert teamID -string "$APPLE_TEAM_ID" "$work/options.plist"
xcodebuild -exportArchive -archivePath "$work/MojeRamki.xcarchive" \
    -exportOptionsPlist "$work/options.plist" -allowProvisioningUpdates \
    -authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" \
    -authenticationKeyIssuerID "$ASC_ISSUER_ID"
