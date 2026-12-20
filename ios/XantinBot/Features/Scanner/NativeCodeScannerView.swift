import SwiftUI
import Vision
import VisionKit

enum ScannerMode {
    case qrReceipt
    case barcodeFood

    var title: String {
        switch self {
        case .qrReceipt: return "Сканер QR-чека (54-ФЗ)"
        case .barcodeFood: return "Сканер штрихкода"
        }
    }

    var hint: String {
        switch self {
        case .qrReceipt: return "Наведите камеру на QR-код внизу кассового чека"
        case .barcodeFood: return "Наведите камеру на штрихкод продукта (EAN-13 / EAN-8)"
        }
    }

    var symbologies: [VNBarcodeSymbology] {
        switch self {
        case .qrReceipt:
            return [.qr]
        case .barcodeFood:
            return [.ean13, .ean8, .upce, .code128, .qr]
        }
    }
}

struct NativeCodeScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let mode: ScannerMode
    let onScanned: (String) -> Void

    @State private var manualCode: String = ""

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    DataScannerRepresentable(symbologies: mode.symbologies) { code in
                        onScanned(code)
                        dismiss()
                    }
                    .ignoresSafeArea(edges: .bottom)

                    VStack(spacing: 8) {
                        Text(mode.hint)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    .padding(.bottom, 28)
                } else {
                    Form {
                        Section {
                            ContentUnavailableView(
                                "Камера недоступна",
                                systemImage: "camera.viewfinder",
                                description: Text("Введите код вручную или разрешите доступ к камере в Настройках iOS.")
                            )
                        }
                        Section("Ввести код вручную") {
                            TextField(mode == .qrReceipt ? "Строка QR-кода (t=...&s=...&fn=...)" : "Штрихкод", text: $manualCode)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            Button("Применить") {
                                let trimmed = manualCode.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !trimmed.isEmpty {
                                    onScanned(trimmed)
                                    dismiss()
                                }
                            }
                            .disabled(manualCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
            }
            .navigationTitle(mode.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
    }
}

private struct DataScannerRepresentable: UIViewControllerRepresentable {
    let symbologies: [VNBarcodeSymbology]
    let onScanned: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onScanned: onScanned)
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: symbologies)],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: true,
            isHighlightingEnabled: true
        )
        controller.delegate = context.coordinator
        try? controller.startScanning()
        return controller
    }

    func updateUIViewController(_ uiViewController: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: DataScannerViewController, coordinator: Coordinator) {
        uiViewController.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let onScanned: (String) -> Void
        private var didDeliver = false

        init(onScanned: @escaping (String) -> Void) {
            self.onScanned = onScanned
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !didDeliver else { return }
            for item in addedItems {
                if case .barcode(let barcode) = item, let payload = barcode.payloadStringValue, !payload.isEmpty {
                    didDeliver = true
                    dataScanner.stopScanning()
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    onScanned(payload)
                    return
                }
            }
        }
    }
}
