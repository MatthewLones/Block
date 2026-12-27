import Foundation
import CoreNFC
import Observation

/// One foreground read per explicit action. All callbacks arrive on the main queue.
/// Never write, format or permanently lock a sticker.
@Observable final class Reader: NSObject, NFCTagReaderSessionDelegate {
    enum Outcome {
        case read(Data), cancelled, error(String)
    }
    // Keep the just-invalidated session separate from the next scan. Its
    // delegate callback is a lower bound on when the success UI can be gone.
    private var closing: NFCTagReaderSession?
    var isClosing: Bool { closing != nil }
    private var current: NFCTagReaderSession?
    private var completion: ((Outcome) -> String?)?
    private var connecting = false

    func start(message: String, completion: @escaping (Outcome) -> String?) {
        guard current == nil else { return }
        guard NFCTagReaderSession.readingAvailable,
              let session = NFCTagReaderSession(pollingOption: .iso14443, delegate: self, queue: .main) else {
            _ = completion(.error("NFC is unavailable. Try again on an unlocked iPhone."))
            return
        }
        current = session
        self.completion = completion
        session.alertMessage = message
        session.begin()
    }

    func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

    func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        guard session === current, !connecting else { return }
        guard tags.count == 1, let tag = tags.first else {
            finish(session, .error("More than one tag was nearby. Separate one sticker from the sheet and try again."))
            return
        }
        guard case let .miFare(chip) = tag, chip.mifareFamily == .ultralight else {
            finish(session, .error("Use a compatible NFC sticker such as an NTAG213, 215 or 216."))
            return
        }
        connecting = true
        session.connect(to: tag) { [weak self] error in
            DispatchQueue.main.async {
                guard let self, self.current === session else { return }
                guard error == nil, chip.identifier.count == 7 else {
                    self.finish(session, .error("Hold the top of your iPhone still against one sticker, then try again."))
                    return
                }
                self.finish(session, .read(chip.identifier))
            }
        }
    }

    private func finish(_ session: NFCTagReaderSession, _ outcome: Outcome) {
        guard current === session else { return }
        let handler = completion
        reset()
        if let error = handler?(outcome) {
            session.invalidate(errorMessage: error)
        } else {
            closing = session
            session.alertMessage = "Block scanned"
            session.invalidate()
        }
    }

    private func reset() {
        connecting = false
        current = nil
        completion = nil
    }

    func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
        if closing === session {
            closing = nil
            return
        }
        guard current === session else { return }
        let handler = completion
        reset()
        let code = (error as? NFCReaderError)?.code
        if code == .readerSessionInvalidationErrorUserCanceled {
            _ = handler?(.cancelled)
        } else {
            _ = handler?(.error(code == .readerSessionInvalidationErrorSessionTimeout
                ? "The scan timed out. Tap Scan again and hold the top of your phone against your Block."
                : "Couldn’t scan. \(error.localizedDescription)"))
        }
    }
}
