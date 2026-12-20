import SwiftUI
import AVKit

struct ContentView: View {
    @StateObject private var drm = FairPlayController()
    @State private var contentURL = ""
    @State private var certificateURL = ""
    @State private var licenceURL = ""
    @State private var headersJSON = "{}"
    @State private var manifestText = ""
    @State private var report: ManifestReport?
    @State private var errorMessage: String?
    @State private var isInspecting = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Inspect stream protection and test provider-authorised FairPlay playback. Protected content keys remain inside Apple's DRM system.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Label("DRM Laboratory", systemImage: "lock.shield")
                }

                Section("Stream") {
                    TextField("HLS or DASH manifest URL", text: $contentURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        Task { await inspectManifest() }
                    } label: {
                        Label(isInspecting ? "Inspecting…" : "Inspect manifest", systemImage: "doc.text.magnifyingglass")
                    }
                    .disabled(isInspecting || URL(string: contentURL)?.scheme == nil)
                }

                if let report {
                    Section("Manifest findings") {
                        LabeledContent("Format", value: report.kind)
                        LabeledContent("DRM indicators", value: report.drmIndicators.isEmpty ? "None recognised" : report.drmIndicators.joined(separator: ", "))
                        LabeledContent("Visible KIDs", value: report.keyIDs.isEmpty ? "None found" : report.keyIDs.joined(separator: "\n"))
                        if !report.keyReferences.isEmpty {
                            Text("Key references")
                                .font(.caption).foregroundStyle(.secondary)
                            ForEach(report.keyReferences, id: \.self) { Text($0).font(.caption.monospaced()).textSelection(.enabled) }
                        }
                        ForEach(report.notes, id: \.self) { Text($0).font(.footnote).foregroundStyle(.secondary) }
                    }
                }

                Section("FairPlay provider configuration") {
                    TextField("Application certificate URL", text: $certificateURL)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Licence server URL", text: $licenceURL)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    VStack(alignment: .leading) {
                        Text("HTTP headers (JSON)")
                            .font(.caption).foregroundStyle(.secondary)
                        TextEditor(text: $headersJSON).frame(minHeight: 90).font(.system(.footnote, design: .monospaced))
                    }
                    Button {
                        startPlayback()
                    } label: {
                        Label("Prepare authorised FairPlay playback", systemImage: "play.rectangle")
                    }
                    .disabled(!validFairPlayConfiguration)
                }

                Section("Playback") {
                    HStack {
                        Button("Play") { drm.play() }.buttonStyle(.borderedProminent)
                        Button("Pause") { drm.pause() }.buttonStyle(.bordered)
                        if drm.isPreparing { ProgressView().padding(.leading, 8) }
                    }
                    if let player = drm.player {
                        VideoPlayer(player: player)
                            .frame(height: 220)
                    } else {
                        Text("Prepare a FairPlay asset, then press Play.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }

                Section("Diagnostics") {
                    if drm.events.isEmpty {
                        Text("No FairPlay events yet.").foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(drm.events.enumerated()), id: \.offset) { _, event in
                            Text(event).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        }
                    }
                    Button("Clear diagnostics", role: .destructive) { drm.reset() }
                }

                if let errorMessage {
                    Section("Inspection error") {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Snoop DRM Lab")
        }
    }

    private var validFairPlayConfiguration: Bool {
        guard let content = URL(string: contentURL), content.scheme != nil,
              let cert = URL(string: certificateURL), cert.scheme != nil,
              let licence = URL(string: licenceURL), licence.scheme != nil else { return false }
        return headersDictionary != nil
    }

    private var headersDictionary: [String: String]? {
        guard let data = headersJSON.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode([String: String].self, from: data)
    }

    private func startPlayback() {
        guard validFairPlayConfiguration,
              let content = URL(string: contentURL),
              let cert = URL(string: certificateURL),
              let licence = URL(string: licenceURL),
              let headers = headersDictionary else { return }
        drm.preparePlayback(contentURL: content, certificateURL: cert, licenceURL: licence, headers: headers)
    }

    @MainActor
    private func inspectManifest() async {
        guard let url = URL(string: contentURL) else { return }
        isInspecting = true
        errorMessage = nil
        defer { isInspecting = false }
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 20
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw NSError(domain: "SnoopDRMLab", code: 10, userInfo: [NSLocalizedDescriptionKey: "Manifest request did not return HTTP 2xx."])
            }
            guard let text = String(data: data, encoding: .utf8) else {
                throw NSError(domain: "SnoopDRMLab", code: 11, userInfo: [NSLocalizedDescriptionKey: "Manifest was not UTF-8 text."])
            }
            manifestText = text
            report = ManifestInspector.inspect(url: url, text: text)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
