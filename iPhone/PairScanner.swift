import AVFoundation
import SwiftUI
import VisionKit

struct PairScanner: UIViewControllerRepresentable {
    let found: (String) -> Void
    let unavailable: () -> Void
    func makeCoordinator() -> Delegate { Delegate(found: found, unavailable: unavailable) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced, recognizesMultipleItems: false,
            isGuidanceEnabled: true, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        do { try scanner.startScanning() }
        catch { Task { @MainActor in context.coordinator.fail() } }
        return scanner
    }
    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Delegate) {
        coordinator.cancel()
        controller.stopScanning()
    }

    @MainActor final class Delegate: NSObject, DataScannerViewControllerDelegate {
        let found: (String) -> Void
        let unavailable: () -> Void
        private var done = false
        init(found: @escaping (String) -> Void, unavailable: @escaping () -> Void) {
            self.found = found
            self.unavailable = unavailable
        }
        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            guard !done else { return }
            for case .barcode(let item) in addedItems {
                if let value = item.payloadStringValue, PhoneGrant(invitation: value) != nil {
                    done = true
                    dataScanner.stopScanning()
                    found(value)
                    return
                }
            }
        }
        func dataScanner(_ dataScanner: DataScannerViewController,
                         becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            fail()
        }
        func cancel() { done = true }
        func fail() {
            guard !done else { return }
            done = true
            unavailable()
        }
    }
}

@MainActor func scannerAllowed() async -> Bool {
    guard DataScannerViewController.isSupported, await AVCaptureDevice.requestAccess(for: .video)
    else { return false }
    return DataScannerViewController.isAvailable
}
