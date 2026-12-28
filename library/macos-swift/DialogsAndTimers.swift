import AppKit
import Foundation
import UniformTypeIdentifiers

// MARK: - Monotonic Clock

@inline(__always)
func monotonicNanoseconds() -> UInt64 {
    DispatchTime.now().uptimeNanoseconds
}

// MARK: - Timer

@MainActor
final class WLTimer {
    private var nsTimer: Timer?
    let userData: UnsafeMutableRawPointer?
    private var lastTimeNs: UInt64

    init(msTimeout: UInt32, userData: UnsafeMutableRawPointer?) {
        self.userData = userData
        self.lastTimeNs = monotonicNanoseconds()

        let interval = Double(msTimeout) / 1000.0
        self.nsTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            assumeMainActor {
                self?.timerFired()
            }
        }
    }

    private func timerFired() {
        let nowNs = monotonicNanoseconds()
        let elapsedSeconds = Double(nowNs &- lastTimeNs) / 1_000_000_000.0
        lastTimeNs = nowNs

        var event = wl_Event()
        event.handled = false
        event.eventType = wl_kEventTypeTimer
        event.timerEvent.userData = userData
        event.timerEvent.timer = toUnretainedHandle(self)
        event.timerEvent.stopTimer = false
        event.timerEvent.secondsSinceLast = elapsedSeconds

        // App-global timer events pass nil for window and window userData
        AppState.shared.dispatchEvent(window: nil, event: &event, userData: nil)

        if event.handled && event.timerEvent.stopTimer {
            stop()
        }
    }

    func stop() {
        nsTimer?.invalidate()
        nsTimer = nil
    }
}

// MARK: - File Open / Save Dialogs

@MainActor
func runFileDialogCommon(
    panel: NSSavePanel,
    opts: UnsafeMutablePointer<wl_FileDialogOpts>,
    results: UnsafeMutablePointer<UnsafeMutablePointer<wl_FileResults>?>,
    isSave: Bool
) -> Bool {
    let options = opts.pointee
    let mode = options.mode.rawValue

    if !isSave, let openPanel = panel as? NSOpenPanel {
        if mode == WLFileDialogMode.file {
            if options.allowMultiple {
                openPanel.allowsMultipleSelection = true
            }
        } else if mode == WLFileDialogMode.folder {
            openPanel.canChooseFiles = false
            openPanel.canChooseDirectories = true
        }
    }

    if mode == WLFileDialogMode.file {
        var allowedTypes: [UTType] = []
        if options.numFilters > 0, let filters = options.filters {
            for i in 0..<Int(options.numFilters) {
                guard let extsPtr = filters[i].exts else { continue }
                let extList = String(cString: extsPtr).components(separatedBy: ";")
                for rawExt in extList {
                    let cleaned = rawExt
                        .trimmingCharacters(in: .whitespaces)
                        .replacingOccurrences(of: "*.", with: "")
                    if !cleaned.isEmpty && cleaned != "*" {
                        if let utType = UTType(filenameExtension: cleaned),
                           !allowedTypes.contains(utType) {
                            allowedTypes.append(utType)
                        }
                    }
                }
            }
        }
        panel.allowedContentTypes = allowedTypes

        if options.allowAll {
            panel.allowsOtherFileTypes = true
        }

        if isSave, let suggestedPtr = options.suggestedFilename {
            panel.nameFieldStringValue = String(cString: suggestedPtr)
        }
    }

    results.pointee = nil
    var succeeded = false

    let processResponse = { (response: NSApplication.ModalResponse) in
        guard response == .OK else { return }

        let urls: [URL]
        if isSave {
            if let url = panel.url {
                urls = [url]
            } else {
                urls = []
            }
        } else if let openPanel = panel as? NSOpenPanel {
            urls = openPanel.urls
        } else {
            urls = []
        }

        let count = urls.count
        let resPtr = UnsafeMutablePointer<wl_FileResults>.allocate(capacity: 1)
        let strArray = UnsafeMutablePointer<UnsafePointer<CChar>?>.allocate(capacity: max(1, count))
        for i in 0..<count {
            strArray[i] = allocateCString(urls[i].path)
        }

        resPtr.initialize(to: wl_FileResults(results: strArray, numResults: Int32(count)))
        results.pointee = resPtr
        succeeded = true
    }

    if let forWindowRef = options.forWindow {
        let winObj = fromUnretainedHandle(forWindowRef, as: WLWindow.self)
        if let nsWin = winObj.nsWindow {
            panel.beginSheetModal(for: nsWin) { response in
                processResponse(response)
                NSApp.stopModal(withCode: response)
            }
            _ = NSApp.runModal(for: nsWin)
        } else {
            processResponse(panel.runModal())
        }
    } else {
        processResponse(panel.runModal())
    }

    return succeeded
}

func freeFileResults(_ results: UnsafeMutablePointer<UnsafeMutablePointer<wl_FileResults>?>) {
    guard let resPtr = results.pointee else { return }
    let count = Int(resPtr.pointee.numResults)
    if let arr = resPtr.pointee.results {
        for i in 0..<count {
            deallocateCString(arr[i])
        }
        arr.deallocate()
    }
    resPtr.deallocate()
    results.pointee = nil
}

// MARK: - MessageBox / Alert

@MainActor
func runMessageBox(
    window: OpaquePointer?,
    params: UnsafeMutablePointer<wl_MessageBoxParams>
) -> UInt32 {
    let p = params.pointee
    let alert = NSAlert()

    if let titlePtr = p.title {
        alert.messageText = String(cString: titlePtr)
    }
    if let msgPtr = p.message {
        alert.informativeText = String(cString: msgPtr)
    }
    alert.showsHelp = p.withHelpButton

    var buttonRetVals: [UInt32] = [WLMessageBoxResult.ok]

    switch p.buttons.rawValue {
    case WLMessageBoxButtons.abortRetryIgnore:
        alert.addButton(withTitle: "Ignore")
        alert.addButton(withTitle: "Retry")
        alert.addButton(withTitle: "Abort")
        buttonRetVals = [
            WLMessageBoxResult.ignore,
            WLMessageBoxResult.retry,
            WLMessageBoxResult.abort,
        ]
    case WLMessageBoxButtons.cancelTryContinue:
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Try Again")
        alert.addButton(withTitle: "Cancel")
        buttonRetVals = [
            WLMessageBoxResult.continue,
            WLMessageBoxResult.tryAgain,
            WLMessageBoxResult.cancel,
        ]
    case WLMessageBoxButtons.ok, WLMessageBoxButtons.defaultButtons:
        alert.addButton(withTitle: "OK")
        buttonRetVals = [WLMessageBoxResult.ok]
    case WLMessageBoxButtons.okCancel:
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "OK")
        buttonRetVals = [WLMessageBoxResult.cancel, WLMessageBoxResult.ok]
    case WLMessageBoxButtons.retryCancel:
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Retry")
        buttonRetVals = [WLMessageBoxResult.cancel, WLMessageBoxResult.retry]
    case WLMessageBoxButtons.yesNo:
        alert.addButton(withTitle: "No")
        alert.addButton(withTitle: "Yes")
        buttonRetVals = [WLMessageBoxResult.no, WLMessageBoxResult.yes]
    case WLMessageBoxButtons.yesNoCancel:
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "No")
        alert.addButton(withTitle: "Yes")
        buttonRetVals = [
            WLMessageBoxResult.cancel,
            WLMessageBoxResult.no,
            WLMessageBoxResult.yes,
        ]
    default:
        alert.addButton(withTitle: "OK")
        buttonRetVals = [WLMessageBoxResult.ok]
    }

    switch p.icon.rawValue {
    case WLMessageBoxIcon.error:
        alert.alertStyle = .critical
    case WLMessageBoxIcon.warning:
        alert.alertStyle = .warning
    default:
        alert.alertStyle = .informational
    }

    let response: NSApplication.ModalResponse
    if let windowRef = window,
       let nsWin = fromUnretainedHandle(windowRef, as: WLWindow.self).nsWindow {
        alert.beginSheetModal(for: nsWin) { returnCode in
            NSApp.stopModal(withCode: returnCode)
        }
        response = NSApp.runModal(for: nsWin)
    } else {
        response = alert.runModal()
    }

    let firstButton = NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    let idx = response.rawValue - firstButton
    if idx >= 0 && idx < buttonRetVals.count {
        return buttonRetVals[idx]
    }

    switch response {
    case .continue:
        return WLMessageBoxResult.continue
    case .stop, .abort:
        return WLMessageBoxResult.abort
    case .cancel:
        return WLMessageBoxResult.cancel
    default:
        return WLMessageBoxResult.ok
    }
}
