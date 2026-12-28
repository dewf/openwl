import AppKit
import Foundation
import UniformTypeIdentifiers

// MARK: - Drop Effect Conversions

func cocoaToWLDropEffectMulti(_ mask: NSDragOperation) -> UInt32 {
    var ret: UInt32 = 0
    if mask.contains(.copy) || mask.contains(.generic) {
        ret |= wl_kDropEffectCopy.rawValue
    }
    if mask.contains(.link) {
        ret |= wl_kDropEffectLink.rawValue
    }
    if mask.contains(.move) || mask.contains(.delete) {
        ret |= wl_kDropEffectMove.rawValue
    }
    if mask.contains(.private) {
        ret |= wl_kDropEffectOther.rawValue
    }
    return ret
}

func cocoaToWLDropEffectSingle(_ operation: NSDragOperation) -> wl_DropEffect {
    if operation.contains(.copy) { return wl_kDropEffectCopy }
    if operation.contains(.link) { return wl_kDropEffectLink }
    if operation.contains(.move) || operation.contains(.delete) { return wl_kDropEffectMove }
    if operation.contains(.generic) { return wl_kDropEffectCopy }
    if operation.contains(.private) { return wl_kDropEffectOther }
    return wl_kDropEffectNone
}

func wlToCocoaDropEffectSingle(_ dropEffects: UInt32) -> NSDragOperation {
    if (dropEffects & wl_kDropEffectCopy.rawValue) != 0 { return .copy }
    if (dropEffects & wl_kDropEffectMove.rawValue) != 0 { return .move }
    if (dropEffects & wl_kDropEffectLink.rawValue) != 0 { return .link }
    if (dropEffects & wl_kDropEffectOther.rawValue) != 0 { return .generic }
    return []
}

func wlToCocoaDropEffectMulti(_ dropEffects: UInt32) -> NSDragOperation {
    var op: NSDragOperation = []
    if (dropEffects & wl_kDropEffectCopy.rawValue) != 0 { op.insert(.copy) }
    if (dropEffects & wl_kDropEffectMove.rawValue) != 0 { op.insert(.move) }
    if (dropEffects & wl_kDropEffectLink.rawValue) != 0 { op.insert(.link) }
    if (dropEffects & wl_kDropEffectOther.rawValue) != 0 { op.insert(.generic) }
    return op
}

// MARK: - Drag Format / UTI Conversions

func wlToCocoaDragFormat(_ dragFormatMIME: String) -> NSPasteboard.PasteboardType? {
    if dragFormatMIME == kWLDragFormatUTF8 {
        return .string
    } else if dragFormatMIME == kWLDragFormatFiles {
        return .fileURL
    } else if let utType = UTType(tag: dragFormatMIME, tagClass: .mimeType, conformingTo: nil) {
        return NSPasteboard.PasteboardType(utType.identifier)
    }
    return nil
}

func cocoaToWLDragFormat(_ pasteboardType: NSPasteboard.PasteboardType) -> String? {
    if pasteboardType == .string {
        return kWLDragFormatUTF8
    }
    if pasteboardType == .fileURL {
        return kWLDragFormatFiles
    }
    guard let utType = UTType(pasteboardType.rawValue) else {
        return nil
    }
    if utType.conforms(to: .utf8PlainText) {
        return kWLDragFormatUTF8
    } else if utType.conforms(to: .fileURL) {
        return kWLDragFormatFiles
    } else {
        return utType.preferredMIMEType
    }
}

// MARK: - Drag Source Data & Pasteboard Writer

@MainActor
final class WLDragData {
    weak var window: WLWindow?
    private var formatSet = Set<String>()
    private(set) var formats: [String] = []

    init(window: WLWindow?) {
        self.window = window
    }

    func addFormat(_ mime: String) {
        if formatSet.insert(mime).inserted {
            formats.append(mime)
        }
    }
}

final class WLRenderPayload {
    var plistObject: Any?
}

// Dedicated NSPasteboardWriting provider so clipboard and drag sessions have independent lifetimes
final class WLPasteboardSource: NSObject, NSPasteboardWriting {
    private nonisolated(unsafe) weak var window: WLWindow?
    private let formats: [String]

    @MainActor
    init(dragData: WLDragData) {
        self.window = dragData.window
        self.formats = dragData.formats
        super.init()
    }

    func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        formats.compactMap { wlToCocoaDragFormat($0) }
    }

    func writingOptions(
        forType type: NSPasteboard.PasteboardType,
        pasteboard: NSPasteboard
    ) -> NSPasteboard.WritingOptions {
        .promised
    }

    func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        guard let mimeFormat = cocoaToWLDragFormat(type) else { return nil }
        let winBits = window.map { Int(bitPattern: toUnretainedHandle($0)) } ?? 0

        return assumeMainActor {
            let winObj: WLWindow? = (winBits != 0)
                ? fromUnretainedHandle(OpaquePointer(bitPattern: winBits)!, as: WLWindow.self)
                : nil
            let payload = WLRenderPayload()
            return withExtendedLifetime(payload) {
                var handled = false
                mimeFormat.withCString { cMime in
                    var event = wl_Event()
                    event.handled = false
                    event.eventType = wl_kEventTypeDragRender
                    event.dragRenderEvent.dragFormat = cMime
                    event.dragRenderEvent.payload = toUnretainedHandle(payload)

                    AppState.shared.dispatchEvent(
                        window: winObj?.handle,
                        event: &event,
                        userData: winObj?.userData
                    )
                    handled = event.handled
                }
                return handled ? payload.plistObject : nil
            }
        }
    }
}

// MARK: - Drop / Clipboard Reader Data

final class WLDropData {
    let pasteboard: NSPasteboard

    private var dataBuffer: UnsafeMutablePointer<UInt8>?
    private var filesStructPtr: UnsafeMutablePointer<wl_Files>?
    private var filenamesArrayPtr: UnsafeMutablePointer<UnsafePointer<CChar>?>?
    private var filenamesCount: Int = 0

    init(pasteboard: NSPasteboard) {
        self.pasteboard = pasteboard
    }

    deinit {
        freeDataBuffer()
        freeFilesBuffer()
    }

    private func freeDataBuffer() {
        if let buf = dataBuffer {
            buf.deallocate()
            dataBuffer = nil
        }
    }

    private func freeFilesBuffer() {
        if let arr = filenamesArrayPtr {
            for i in 0..<filenamesCount {
                deallocateCString(arr[i])
            }
            arr.deallocate()
            filenamesArrayPtr = nil
        }
        filenamesCount = 0
        if let structPtr = filesStructPtr {
            structPtr.deallocate()
            filesStructPtr = nil
        }
    }

    @MainActor
    func hasFormat(_ mime: String) -> Bool {
        if mime == kWLDragFormatFiles {
            let options: [NSPasteboard.ReadingOptionKey: Any] = [
                .urlReadingFileURLsOnly: true,
            ]
            return pasteboard.canReadObject(forClasses: [NSURL.self], options: options)
        }
        guard let pbType = wlToCocoaDragFormat(mime),
              let available = pasteboard.types else {
            return false
        }
        return available.contains(pbType)
    }

    @MainActor
    func getFormat(
        _ mime: String,
        outData: UnsafeMutablePointer<UnsafeRawPointer?>,
        outSize: UnsafeMutablePointer<Int>
    ) -> Bool {
        guard let pbType = wlToCocoaDragFormat(mime),
              let available = pasteboard.types,
              available.contains(pbType),
              let data = pasteboard.data(forType: pbType) else {
            outData.pointee = nil
            outSize.pointee = 0
            return false
        }

        freeDataBuffer()

        let count = data.count
        // Allocate count + 1 zeroed bytes so text consumers using %s have a trailing NUL safety byte
        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: count + 1)
        buf.initialize(repeating: 0, count: count + 1)
        if count > 0 {
            data.copyBytes(to: buf, count: count)
        }
        dataBuffer = buf
        outData.pointee = UnsafeRawPointer(buf)
        outSize.pointee = count
        return true
    }

    @MainActor
    func getFiles(outFiles: UnsafeMutablePointer<UnsafePointer<wl_Files>?>) -> Bool {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
        ]
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL],
              !urls.isEmpty else {
            outFiles.pointee = nil
            return false
        }

        freeFilesBuffer()

        let count = urls.count
        let arr = UnsafeMutablePointer<UnsafePointer<CChar>?>.allocate(capacity: count)
        for i in 0..<count {
            arr[i] = allocateCString(urls[i].path)
        }

        let filesPtr = UnsafeMutablePointer<wl_Files>.allocate(capacity: 1)
        filesPtr.pointee = wl_Files(filenames: arr, numFiles: Int32(count))

        filenamesArrayPtr = arr
        filenamesCount = count
        filesStructPtr = filesPtr

        outFiles.pointee = UnsafePointer(filesPtr)
        return true
    }
}
