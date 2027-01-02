import AVFoundation
import SwiftUI
import VisionKit

/// Reads a QR code, or takes what was copied. It closes once `found` accepts the text.
struct ScanSheet: View {
    /// Another page takes its place instead.
    var stays = false
    let found: (String) async throws -> Void
    @Environment(\.dismiss) private var close
    @State private var action = Action()
    @State private var canScan = false

    var body: some View {
        NavigationStack {
            Group { if canScan { Camera { take($0) }.ignoresSafeArea() } else { ContentUnavailableView("No Camera", systemImage: "camera") } }
                .safeAreaInset(edge: .bottom) {
                    PasteButton(payloadType: String.self) { if let text = $0.first { take(text) } }
                        .buttonBorderShape(.capsule).controlSize(.large).padding(.bottom, 10)
                }
                .background(Color.page.ignoresSafeArea())
                .navigationTitle("Scan").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { IconButton("Close", "x") { close() } } }
        }
        .acting(action)
        .task {
            guard DataScannerViewController.isSupported else { return }
            canScan = await AVCaptureDevice.requestAccess(for: .video)
        }
    }

    private func take(_ text: String) {
        guard action.problem.isEmpty else { return }
        action.run {
            try await found(text)
            if !stays { close() }
        }
    }
}

/// What makes the codes of a website. Some show the bare key instead of an address.
func codeAddress(_ text: String) throws -> String {
    if isInvite(text) { throw CoreError(message: "This code adds a device. Scan it on the new device") }
    return text.hasPrefix("otpauth://") ? text : "otpauth://totp/?secret=\(text.filter { !$0.isWhitespace }.uppercased())"
}

private struct Camera: UIViewControllerRepresentable {
    let found: (String) -> Void

    final class Coordinator: DataScannerViewControllerDelegate {
        var found: (String) -> Void

        init(found: @escaping (String) -> Void) { self.found = found }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let code) in items { if let text = code.payloadStringValue { return found(text) } }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(found: found) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.found = found
        try? scanner.startScanning()
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) { scanner.stopScanning() }
}
