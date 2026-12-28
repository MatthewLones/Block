import SwiftUI
import CryptoKit
import CoreImage.CIFilterBuiltins
import AVFoundation
import VisionKit

enum PaperKey {
    static func fresh() -> String { "BLOCK-PAPER-1:" + CompanionTransport.credential() }
    static func verifier(_ input: String) -> Data { Data(SHA256.hash(data: Data(input.utf8))) }

    // No temporary PDF, photo-library item or saved copy. The print system owns the job.
    @MainActor static func printOnce(completed: @escaping (Data?) -> Void) {
        guard UIPrintInteractionController.isPrintingAvailable else { completed(nil); return }
        let secret = fresh()
        let hash = verifier(secret)
        let generator = CIFilter.qrCodeGenerator()
        generator.message = Data(secret.utf8)
        generator.correctionLevel = "Q"
        guard let output = generator.outputImage?.transformed(by: CGAffineTransform(scaleX: 14, y: 14)),
              let qr = CIContext().createCGImage(output, from: output.extent) else { completed(nil); return }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let page = UIGraphicsImageRenderer(size: CGSize(width: 1650, height: 2200), format: format).image { c in
            UIColor.white.setFill()
            c.fill(CGRect(x:0,y:0,width:1650,height:2200))
            let side = CGFloat(qr.width)
            let rect = CGRect(x:825-side/2, y:350, width:side, height:side)
            c.cgContext.interpolationQuality = .none
            UIImage(cgImage:qr).draw(in:rect)
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            ("Block" as NSString).draw(in:CGRect(x:0,y:rect.maxY+76,width:1650,height:110),
                withAttributes:[.font:UIFont.systemFont(ofSize:68,weight:.bold),.foregroundColor:UIColor.black,.paragraphStyle:paragraph])
            UIColor.lightGray.setStroke()
            UIBezierPath(roundedRect:rect.insetBy(dx:-86,dy:-84).union(CGRect(x:rect.minX,y:rect.maxY,width:side,height:220)),cornerRadius:48).stroke()
        }
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary:nil)
        info.outputType = .grayscale
        info.jobName = "Block · paper key"
        controller.printInfo = info
        controller.showsNumberOfCopies = false
        controller.printingItem = page
        let shown = controller.present(animated: true) { job, printed, error in
            job.printingItem = nil
            job.printInfo = nil
            completed(printed && error == nil ? hash : nil)
        }
        if !shown { controller.printingItem = nil; completed(nil) }
    }
}

struct PaperPanel: View {
    @Environment(Model.self) var model
    @Environment(\.dismiss) var dismiss
    @State private var printing = false
    @State private var failed = false
    @State private var confirm = false
    private var replacing: Bool { model.data.paper != nil }
    var body: some View {
        VStack(spacing: 18) {
            PanelHeader(title: "Paper Block") { dismiss() }
            ScrollView {
                VStack(spacing: 20) {
                    Image(systemName: "printer.fill").font(.system(size: 54)).foregroundStyle(Style.mint).padding(.top, 18)
                    Text(replacing ? "Replace your print" : "Print once. Scan anytime.").font(Style.heading(30))
                    Text("Scan the same paper to start and end sessions on this iPhone. Block can’t show the code again once you close the print sheet.")
                    Text("Keep the paper private. Screenshots, copies and saved print jobs work too.").font(.subheadline).foregroundStyle(.secondary)
                    if failed { Text("No new key was saved. Try printing again.").foregroundStyle(Style.mint) }
                }.multilineTextAlignment(.center)
            }
            Action(replacing ? "Replace and print" : "Print my Block", "printer") {
                if replacing { confirm = true } else { printKey() }
            }.disabled(printing || model.active)
        }.padding(.horizontal,20).padding(.bottom,18).interactiveDismissDisabled(printing)
            .alert("Replace the printed code?",isPresented:$confirm) {
                Button("Cancel", role:.cancel) {}
                Button("Replace and print",role:.destructive) { printKey() }
            } message: { Text("Once the new print is accepted, the old paper and all its copies will stop working.") }
    }

    private func printKey() {
        guard !model.active, !printing else { return }
        printing = true
        PaperKey.printOnce { verifier in
            printing = false
            if let verifier, model.setPaper(verifier) { dismiss() }
            else { failed = true }
        }
    }
}

struct ScanPaper: View {
    @Environment(Model.self) var model
    @Environment(\.dismiss) var dismiss
    @State private var ready = false
    @State private var problem: String?
    @State private var handled = false
    var body: some View {
        ZStack {
            Style.ink.ignoresSafeArea()
            if ready {
                Scanner { value in
                    guard !handled else { return }
                    if model.usePaper(value) { handled = true; dismiss() }
                    else { problem = "That code doesn’t match this Block." }
                } failed: { ready = false; problem = "Camera unavailable." }.ignoresSafeArea()
            }
            VStack {
                PanelHeader(title: "Scan paper") { dismiss() }
                    .padding(.horizontal,18).background(.black.opacity(0.55))
                Spacer()
                if let problem {
                    Text(problem).padding(16).background(.black.opacity(0.8),in:RoundedRectangle(cornerRadius:18))
                }
            }.padding(.bottom,24)
        }.preferredColorScheme(.dark)
        .task {
            guard DataScannerViewController.isSupported,
                  await AVCaptureDevice.requestAccess(for:.video), DataScannerViewController.isAvailable else {
                problem = "Allow camera access in Settings. If scanning is unavailable, use Lost your Block? in Settings."
                return
            }
            ready = true
        }
    }
}

private struct Scanner: UIViewControllerRepresentable {
    let found: (String) -> Void
    let failed: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(parent:self) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes:[.barcode(symbologies:[.qr])],
                                                recognizesMultipleItems:false, isHighlightingEnabled:true)
        scanner.delegate = context.coordinator
        Task { @MainActor in
            do { try scanner.startScanning() } catch { failed() }
        }
        return scanner
    }
    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let parent: Scanner
        init(parent: Scanner) { self.parent = parent }
        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                if case .barcode(let barcode) = item, let text = barcode.payloadStringValue { parent.found(text) }
            }
        }
        func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            parent.failed()
        }
    }
}
