import AppKit
import Foundation

// MARK: - Icons

@MainActor
final class WLIcon {
    let image: NSImage

    init(image: NSImage) {
        self.image = image
    }

    static func resolveResourcePath(_ filename: String) -> String? {
        if let bundled = Bundle.main.path(forResource: filename, ofType: nil) {
            return bundled
        }
        if FileManager.default.fileExists(atPath: filename) {
            return filename
        }
        return nil
    }

    static func loadFromFile(_ filename: String, sizeToWidth maxDim: Int) -> WLIcon? {
        guard maxDim > 0,
              let path = resolveResourcePath(filename),
              let sourceImage = NSImage(contentsOfFile: path),
              sourceImage.isValid,
              sourceImage.size.width > 0,
              sourceImage.size.height > 0 else {
            return nil
        }

        let targetSize = sizeToFit(sourceImage.size, maxWidth: maxDim, maxHeight: maxDim)
        let scaled = resizeImage(sourceImage, to: targetSize)
        return WLIcon(image: scaled)
    }

    private static func sizeToFit(_ source: NSSize, maxWidth: Int, maxHeight: Int) -> NSSize {
        let sourceAspect = source.width / source.height
        let targetAspect = CGFloat(maxWidth) / CGFloat(maxHeight)
        if sourceAspect <= targetAspect {
            let h = CGFloat(maxHeight)
            let w = floor(sourceAspect * h)
            return NSSize(width: max(1, w), height: max(1, h))
        } else {
            let w = CGFloat(maxWidth)
            let h = floor(w / sourceAspect)
            return NSSize(width: max(1, w), height: max(1, h))
        }
    }

    private static func resizeImage(_ sourceImage: NSImage, to newSize: NSSize) -> NSImage {
        NSImage(size: newSize, flipped: false) { dstRect in
            sourceImage.draw(
                in: dstRect,
                from: .zero,
                operation: .copy,
                fraction: 1.0
            )
            return true
        }
    }
}

// MARK: - Accelerators & Actions

final class WLAccelerator {
    let key: wl_KeyEnum
    let modifiers: UInt32

    init(key: wl_KeyEnum, modifiers: UInt32) {
        self.key = key
        self.modifiers = modifiers
    }
}

@MainActor
final class WLAction: NSObject {
    let id: Int32
    let label: String
    let icon: WLIcon?
    let accel: WLAccelerator?

    init(id: Int32, rawLabel: String, icon: WLIcon?, accel: WLAccelerator?) {
        self.id = id
        // macOS menus do not use '&' mnemonics
        self.label = rawLabel.replacingOccurrences(of: "&", with: "")
        self.icon = icon
        self.accel = accel
        super.init()
    }
}

// MARK: - Menus

@MainActor
final class WLMenuItem {
    let menuItem: NSMenuItem

    init(menuItem: NSMenuItem) {
        self.menuItem = menuItem
    }
}

@MainActor
final class WLMenu {
    let menu: NSMenu

    init(menu: NSMenu = NSMenu()) {
        self.menu = menu
    }

    func addAction(_ action: WLAction) -> WLMenuItem {
        let keyEquivalent: String
        var modMask: NSEvent.ModifierFlags = []

        if let accel = action.accel {
            keyEquivalent = Self.keyEquivalentString(for: accel.key)
            modMask = wlToCocoaModifiers(accel.modifiers)
        } else {
            keyEquivalent = ""
        }

        let item = menu.addItem(
            withTitle: action.label,
            action: #selector(WLAppDelegate.menuItemAction(_:)),
            keyEquivalent: keyEquivalent
        )
        if action.accel != nil {
            item.keyEquivalentModifierMask = modMask
        }
        item.representedObject = action

        if let icon = action.icon {
            item.image = icon.image
            #if compiler(>=6.4)
            if #available(macOS 27.0, *) {
                item.preferredImageVisibility = .visible
            }
            #endif
        }

        return WLMenuItem(menuItem: item)
    }

    static func addSubmenuCommon(parent: NSMenu, rawLabel: String, child: NSMenu) -> WLMenuItem {
        let title = rawLabel.replacingOccurrences(of: "&", with: "")
        let item = parent.addItem(withTitle: title, action: nil, keyEquivalent: "")
        child.title = title
        item.submenu = child
        return WLMenuItem(menuItem: item)
    }

    private static func keyEquivalentString(for key: wl_KeyEnum) -> String {
        switch key {
        case wl_kKeyEscape:
            return "\u{1b}"
        case wl_kKeyReturn, wl_kKeyKPEnter:
            return "\r"
        case wl_kKeyTab:
            return "\t"
        case wl_kKeySpace:
            return " "
        case wl_kKeyBackspace:
            return "\u{08}"
        case wl_kKeyDelete:
            return "\u{7f}"
        case wl_kKeyUpArrow:
            return String(UnicodeScalar(NSUpArrowFunctionKey)!)
        case wl_kKeyDownArrow:
            return String(UnicodeScalar(NSDownArrowFunctionKey)!)
        case wl_kKeyLeftArrow:
            return String(UnicodeScalar(NSLeftArrowFunctionKey)!)
        case wl_kKeyRightArrow:
            return String(UnicodeScalar(NSRightArrowFunctionKey)!)
        default:
            if let info = KeyMap.shared.reverseKeymap[key.rawValue], info.stringRep.count == 1 {
                return info.stringRep.lowercased()
            }
            return ""
        }
    }
}

@MainActor
final class WLMenuBar {
    let menuBar: NSMenu

    init(menuBar: NSMenu) {
        self.menuBar = menuBar
    }
}
