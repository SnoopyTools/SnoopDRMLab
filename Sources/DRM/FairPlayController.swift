import AVFoundation
import Combine
import Foundation

@MainActor
final class FairPlayController: NSObject, ObservableObject {
    @Published private(set) var events: [String] = []
    @Published private(set) var isPreparing = false
    @Published private(set) var player: AVPlayer?

    private var asset: AVURLAsset?
    private var playerItem: AVPlayerItem?
    private var keyDelegate: FairPlayResourceLoader?
    private var player: AVPlayer?

    func reset() {
        player?.pause()
        player = nil
        playerItem = nil
        asset = nil
        keyDelegate = nil
        events.removeAll()
    }

    func addEvent(_ message: String) {
        let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        events.insert("[\(stamp)] \(message)", at: 0)
        if events.count > 150 { events.removeLast() }
    }

    func preparePlayback(contentURL: URL, certificateURL: URL, licenceURL: URL, headers: [String: String]) {
        reset()
        isPreparing = true
        addEvent("Preparing FairPlay asset. Licence payloads and key material are not logged.")

        let delegate = FairPlayResourceLoader(certificateURL: certificateURL, licenceURL: licenceURL, headers: headers) { [weak self] message in
            Task { @MainActor in self?.addEvent(message) }
        }
        keyDelegate = delegate

        let newAsset = AVURLAsset(url: contentURL)
        newAsset.resourceLoader.setDelegate(delegate, queue: DispatchQueue(label: "com.snoopytools.snoopdrmlab.fps"))
        asset = newAsset

        Task {
            do {
                let playable = try await newAsset.load(.isPlayable)
                guard playable else {
                    addEvent("Asset reports that it is not playable.")
                    isPreparing = false
                    return
                }
                let item = AVPlayerItem(asset: newAsset)
                playerItem = item
                player = AVPlayer(playerItem: item)
                addEvent("Asset prepared. Start playback to trigger the FairPlay licence exchange.")
            } catch {
                addEvent("Asset preparation failed: \(error.localizedDescription)")
            }
            isPreparing = false
        }
    }

    func play() { player?.play() }
    func pause() { player?.pause() }
}

private final class FairPlayResourceLoader: NSObject, AVAssetResourceLoaderDelegate {
    private let certificateURL: URL
    private let licenceURL: URL
    private let headers: [String: String]
    private let log: (String) -> Void
    private let session: URLSession

    init(certificateURL: URL, licenceURL: URL, headers: [String: String], log: @escaping (String) -> Void) {
        self.certificateURL = certificateURL
        self.licenceURL = licenceURL
        self.headers = headers
        self.log = log
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 60
        self.session = URLSession(configuration: config)
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        guard let url = loadingRequest.request.url, url.scheme?.lowercased() == "skd" else {
            return false
        }
        guard let dataRequest = loadingRequest.dataRequest else {
            loadingRequest.finishLoading(with: NSError(domain: "SnoopDRMLab", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Missing FairPlay data request."]))
            return true
        }

        let contentIdentifier = Data(url.absoluteString.utf8)
        Task {
            do {
                log("FairPlay content-key request received.")
                let certificateRequest = URLRequest(url: certificateURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
                let (certificate, certResponse) = try await session.data(for: certificateRequest)
                guard let cert = certResponse as? HTTPURLResponse, (200..<300).contains(cert.statusCode), !certificate.isEmpty else {
                    throw NSError(domain: "SnoopDRMLab", code: 2, userInfo: [NSLocalizedDescriptionKey: "Certificate request failed."])
                }
                log("Application certificate retrieved.")

                let spc = try await loadingRequest.streamingContentKeyRequestData(
                    forApp: certificate,
                    contentIdentifier: contentIdentifier,
                    options: nil
                )
                log("SPC generated; sending challenge to the configured licence service.")

                var licenceRequest = URLRequest(url: licenceURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
                licenceRequest.httpMethod = "POST"
                licenceRequest.httpBody = spc
                licenceRequest.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                for (name, value) in headers { licenceRequest.setValue(value, forHTTPHeaderField: name) }

                let (ckc, response) = try await session.data(for: licenceRequest)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), !ckc.isEmpty else {
                    throw NSError(domain: "SnoopDRMLab", code: 3, userInfo: [NSLocalizedDescriptionKey: "Licence service returned an unsuccessful response."])
                }
                log("Licence service returned a response. Payload intentionally not displayed or saved.")

                loadingRequest.dataRequest?.respond(with: ckc)
                loadingRequest.finishLoading()
                log("FairPlay response supplied to AVFoundation; secure key handling remains inside the platform DRM system.")
            } catch {
                log("FairPlay request failed: \(error.localizedDescription)")
                loadingRequest.finishLoading(with: error)
            }
        }
        _ = dataRequest
        return true
    }
}
