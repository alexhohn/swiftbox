import HomeboxKit
import SwiftUI
import VisionKit

/// Scans a Homebox label (QR) or a product barcode, with a typed asset ID
/// as fallback (no camera, simulator, damaged label).
struct ScannerView: View {
    /// Called once with what was read; the sheet then closes.
    var onCode: (ScannedCode) -> Void

    @Environment(SessionModel.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var manualEntry = ""
    @FocusState private var manualFocused: Bool
    @State private var handled = false

    private var scannerAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if scannerAvailable {
                    DataScanner { payload, symbology in
                        deliver(ScannedCode.parse(payload, server: session.serverURL, symbology: symbology))
                    }
                    .ignoresSafeArea(edges: .bottom)
                    .overlay(alignment: .top) {
                        Text("Point the camera at a Homebox label or a barcode.")
                            .font(.subheadline)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .glassBackground(in: .capsule)
                            .padding(.top, 12)
                    }
                } else {
                    ContentUnavailableView {
                        Label("Scanner Unavailable", systemImage: "camera.metering.unknown")
                    } description: {
                        Text(DataScannerViewController.isSupported
                             ? "Allow camera access in Settings to scan labels. You can type an asset ID below."
                             : "This device cannot scan codes. You can type an asset ID below.")
                    }
                }
                manualBar
            }
            .navigationTitle("Scan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
            }
            .onAppear { if !scannerAvailable { manualFocused = true } }
        }
    }

    private var manualBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "number")
                .foregroundStyle(.secondary)
            TextField("Asset ID (000-123)", text: $manualEntry)
                .keyboardType(.numbersAndPunctuation)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($manualFocused)
                .submitLabel(.go)
                .onSubmit(submitManual)
            Button("Open", action: submitManual)
                .buttonStyle(.borderedProminent)
                .disabled(ScannedCode.parseAssetID(manualEntry) == nil)
        }
        .padding()
        .background(.bar)
    }

    private func submitManual() {
        guard let asset = ScannedCode.parseAssetID(manualEntry) else { return }
        deliver(ScannedCode(kind: .asset(asset)))
    }

    private func deliver(_ code: ScannedCode) {
        guard !handled else { return }
        handled = true
        onCode(code)
        dismiss()
    }
}

/// `DataScannerViewController` for QR codes and common barcodes.
private struct DataScanner: UIViewControllerRepresentable {
    var onRecognize: (String, ScannedCode.Symbology) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr, .microQR, .ean8, .ean13, .upce, .code128, .code39, .dataMatrix])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onRecognize: onRecognize) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onRecognize: (String, ScannedCode.Symbology) -> Void
        init(onRecognize: @escaping (String, ScannedCode.Symbology) -> Void) { self.onRecognize = onRecognize }

        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                guard case .barcode(let barcode) = item, let payload = barcode.payloadStringValue else { continue }
                let symbology: ScannedCode.Symbology = switch barcode.observation.symbology {
                case .qr, .microQR: .qr
                case .ean8, .ean13, .upce: .retail
                default: .other
                }
                scanner.stopScanning()
                onRecognize(payload, symbology)
                return
            }
        }
    }
}
