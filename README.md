# Snoop DRM Lab

A separate iOS SwiftUI experimental app for inspecting HLS/DASH DRM metadata and testing **authorised FairPlay Streaming playback**.

## Included
- HLS and DASH manifest inspection.
- Reports DRM scheme indicators and visible Key IDs (KIDs) from manifest metadata.
- FairPlay configuration: content URL, application certificate URL, licence URL and optional HTTP headers.
- Uses Apple's AVFoundation content-key flow to request an SPC, send it to the configured licence service, and provide the returned CKC to AVFoundation for playback.
- Diagnostic events with secrets and licence payloads deliberately redacted.
- No export, logging, persistence or display of raw content keys or licence payloads.

## Not included
- DRM circumvention or extraction of protected keys from the secure DRM subsystem.
- A generic licence-server adapter that can guess a provider's protocol. FairPlay providers differ in certificate format, content identifier mapping, headers, challenge wrapping and CKC response format.
- Widevine playback on iOS. Widevine needs a supported platform/device SDK and a provider-approved integration; it is not an AVFoundation feature.

## Build
1. Install Xcode and XcodeGen.
2. From this directory run `xcodegen generate`.
3. Open `SnoopDRMLab.xcodeproj` in Xcode.
4. Configure the FairPlay certificate URL, licence URL, and provider-required headers.
5. Use a test stream and credentials for which you have playback and offline rights.

The app currently implements online FairPlay playback. Persistent/offline FairPlay licences require provider-specific entitlement and renewal behaviour and are a follow-on task.

## Provider integration warning
The configured licence endpoint must accept Apple's SPC request and return the CKC in the format expected by the provider integration. Some providers require request/response JSON or binary wrappers; adapt `FairPlayController` to the provider's documented protocol. Do not paste production secrets into source control.
