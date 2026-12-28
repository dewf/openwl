import AppKit

// Hardware virtual key codes from Carbon HIToolbox/Events.h (avoids linking legacy Carbon)
enum MacKeyCode {
    static let ansiA: UInt16 = 0x00
    static let ansiS: UInt16 = 0x01
    static let ansiD: UInt16 = 0x02
    static let ansiF: UInt16 = 0x03
    static let ansiH: UInt16 = 0x04
    static let ansiG: UInt16 = 0x05
    static let ansiZ: UInt16 = 0x06
    static let ansiX: UInt16 = 0x07
    static let ansiC: UInt16 = 0x08
    static let ansiV: UInt16 = 0x09
    static let ansiB: UInt16 = 0x0B
    static let ansiQ: UInt16 = 0x0C
    static let ansiW: UInt16 = 0x0D
    static let ansiE: UInt16 = 0x0E
    static let ansiR: UInt16 = 0x0F
    static let ansiY: UInt16 = 0x10
    static let ansiT: UInt16 = 0x11
    static let ansi1: UInt16 = 0x12
    static let ansi2: UInt16 = 0x13
    static let ansi3: UInt16 = 0x14
    static let ansi4: UInt16 = 0x15
    static let ansi6: UInt16 = 0x16
    static let ansi5: UInt16 = 0x17
    static let ansi9: UInt16 = 0x19
    static let ansi7: UInt16 = 0x1A
    static let ansi8: UInt16 = 0x1C
    static let ansi0: UInt16 = 0x1D
    static let ansiO: UInt16 = 0x1F
    static let ansiU: UInt16 = 0x20
    static let ansiI: UInt16 = 0x22
    static let ansiP: UInt16 = 0x23
    static let returnKey: UInt16 = 0x24
    static let ansiL: UInt16 = 0x25
    static let ansiJ: UInt16 = 0x26
    static let ansiK: UInt16 = 0x28
    static let ansiN: UInt16 = 0x2D
    static let ansiM: UInt16 = 0x2E
    static let tab: UInt16 = 0x30
    static let space: UInt16 = 0x31
    static let delete: UInt16 = 0x33
    static let escape: UInt16 = 0x35
    static let rightCommand: UInt16 = 0x36
    static let command: UInt16 = 0x37
    static let shift: UInt16 = 0x38
    static let capsLock: UInt16 = 0x39
    static let option: UInt16 = 0x3A
    static let control: UInt16 = 0x3B
    static let rightShift: UInt16 = 0x3C
    static let rightOption: UInt16 = 0x3D
    static let rightControl: UInt16 = 0x3E
    static let function: UInt16 = 0x3F
    static let f17: UInt16 = 0x40
    static let keypadDecimal: UInt16 = 0x41
    static let keypadMultiply: UInt16 = 0x43
    static let keypadPlus: UInt16 = 0x45
    static let keypadClear: UInt16 = 0x47
    static let volumeUp: UInt16 = 0x48
    static let volumeDown: UInt16 = 0x49
    static let mute: UInt16 = 0x4A
    static let keypadDivide: UInt16 = 0x4B
    static let keypadEnter: UInt16 = 0x4C
    static let keypadMinus: UInt16 = 0x4E
    static let f18: UInt16 = 0x4F
    static let f19: UInt16 = 0x50
    static let keypadEquals: UInt16 = 0x51
    static let keypad0: UInt16 = 0x52
    static let keypad1: UInt16 = 0x53
    static let keypad2: UInt16 = 0x54
    static let keypad3: UInt16 = 0x55
    static let keypad4: UInt16 = 0x56
    static let keypad5: UInt16 = 0x57
    static let keypad6: UInt16 = 0x58
    static let keypad7: UInt16 = 0x59
    static let keypad8: UInt16 = 0x5B
    static let keypad9: UInt16 = 0x5C
    static let f5: UInt16 = 0x60
    static let f6: UInt16 = 0x61
    static let f7: UInt16 = 0x62
    static let f3: UInt16 = 0x63
    static let f8: UInt16 = 0x64
    static let f9: UInt16 = 0x65
    static let f11: UInt16 = 0x67
    static let f13: UInt16 = 0x69
    static let f16: UInt16 = 0x6A
    static let f14: UInt16 = 0x6B
    static let f10: UInt16 = 0x6D
    static let f12: UInt16 = 0x6F
    static let f15: UInt16 = 0x71
    static let home: UInt16 = 0x73
    static let pageUp: UInt16 = 0x74
    static let forwardDelete: UInt16 = 0x75
    static let f4: UInt16 = 0x76
    static let end: UInt16 = 0x77
    static let f2: UInt16 = 0x78
    static let pageDown: UInt16 = 0x79
    static let f1: UInt16 = 0x7A
    static let leftArrow: UInt16 = 0x7B
    static let rightArrow: UInt16 = 0x7C
    static let downArrow: UInt16 = 0x7D
    static let upArrow: UInt16 = 0x7E
}

struct KeyInfo {
    let code: UInt16
    let key: wl_KeyEnum
    let stringRep: String
    let cStringPtr: UnsafePointer<CChar>
    let suppressCharEvent: Bool
    let location: wl_KeyLocation

    init(
        code: UInt16,
        key: wl_KeyEnum,
        stringRep: String,
        suppressCharEvent: Bool,
        location: wl_KeyLocation = wl_kKeyLocationDefault
    ) {
        self.code = code
        self.key = key
        self.stringRep = stringRep
        self.cStringPtr = allocateCString(stringRep)
        self.suppressCharEvent = suppressCharEvent
        self.location = location
    }
}

@MainActor
final class KeyMap {
    static let shared = KeyMap()

    let codeToKeyInfo: [UInt16: KeyInfo]
    let scalarToKeyInfo: [UnicodeScalar: KeyInfo]
    let reverseKeymap: [UInt32: KeyInfo]

    private init() {
        let fixedEntries: [KeyInfo] = [
            KeyInfo(code: 0xFFFF, key: wl_kKeyUnknown, stringRep: "(unknown)", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.escape, key: wl_kKeyEscape, stringRep: "Escape", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.returnKey, key: wl_kKeyReturn, stringRep: "Return", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.tab, key: wl_kKeyTab, stringRep: "Tab", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.capsLock, key: wl_kKeyCapsLock, stringRep: "CapsLock", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.space, key: wl_kKeySpace, stringRep: "Space", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.delete, key: wl_kKeyBackspace, stringRep: "Backspace", suppressCharEvent: true),

            // Function keys
            KeyInfo(code: MacKeyCode.f1, key: wl_kKeyF1, stringRep: "F1", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.f2, key: wl_kKeyF2, stringRep: "F2", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.f3, key: wl_kKeyF3, stringRep: "F3", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.f4, key: wl_kKeyF4, stringRep: "F4", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.f5, key: wl_kKeyF5, stringRep: "F5", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.f6, key: wl_kKeyF6, stringRep: "F6", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.f7, key: wl_kKeyF7, stringRep: "F7", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.f8, key: wl_kKeyF8, stringRep: "F8", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.f9, key: wl_kKeyF9, stringRep: "F9", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.f10, key: wl_kKeyF10, stringRep: "F10", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.f11, key: wl_kKeyF11, stringRep: "F11", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.f12, key: wl_kKeyF12, stringRep: "F12", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.f13, key: wl_kKeyF13, stringRep: "F13", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.f14, key: wl_kKeyF14, stringRep: "F14", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.f15, key: wl_kKeyF15, stringRep: "F15", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.f16, key: wl_kKeyF16, stringRep: "F16", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.f17, key: wl_kKeyF17, stringRep: "F17", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.f18, key: wl_kKeyF18, stringRep: "F18", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.f19, key: wl_kKeyF19, stringRep: "F19", suppressCharEvent: true),

            // Navigation / Home-End block
            KeyInfo(code: MacKeyCode.function, key: wl_kKeyFn, stringRep: "Fn", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.forwardDelete, key: wl_kKeyDelete, stringRep: "Delete", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.home, key: wl_kKeyHome, stringRep: "Home", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.end, key: wl_kKeyEnd, stringRep: "End", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.pageUp, key: wl_kKeyPageUp, stringRep: "PageUp", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.pageDown, key: wl_kKeyPageDown, stringRep: "PageDown", suppressCharEvent: true),

            // Modifiers
            KeyInfo(code: MacKeyCode.command, key: wl_kKeyWinCommand, stringRep: "Left Command", suppressCharEvent: true, location: wl_kKeyLocationLeft),
            KeyInfo(code: MacKeyCode.rightCommand, key: wl_kKeyWinCommand, stringRep: "Right Command", suppressCharEvent: true, location: wl_kKeyLocationRight),
            KeyInfo(code: MacKeyCode.option, key: wl_kKeyAltOption, stringRep: "Left Option", suppressCharEvent: false, location: wl_kKeyLocationLeft),
            KeyInfo(code: MacKeyCode.rightOption, key: wl_kKeyAltOption, stringRep: "Right Option", suppressCharEvent: false, location: wl_kKeyLocationRight),
            KeyInfo(code: MacKeyCode.shift, key: wl_kKeyShift, stringRep: "Left Shift", suppressCharEvent: false, location: wl_kKeyLocationLeft),
            KeyInfo(code: MacKeyCode.rightShift, key: wl_kKeyShift, stringRep: "Right Shift", suppressCharEvent: false, location: wl_kKeyLocationRight),
            KeyInfo(code: MacKeyCode.control, key: wl_kKeyControl, stringRep: "Left Control", suppressCharEvent: false, location: wl_kKeyLocationLeft),
            KeyInfo(code: MacKeyCode.rightControl, key: wl_kKeyControl, stringRep: "Right Control", suppressCharEvent: false, location: wl_kKeyLocationRight),

            // Media
            KeyInfo(code: MacKeyCode.volumeUp, key: wl_kKeyMediaVolumeUp, stringRep: "VolumeUp", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.volumeDown, key: wl_kKeyMediaVolumeDown, stringRep: "VolumeDown", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.mute, key: wl_kKeyMediaMute, stringRep: "Mute", suppressCharEvent: true),

            // Numeric Keypad
            KeyInfo(code: MacKeyCode.keypad0, key: wl_kKeyKP0, stringRep: "KP 0", suppressCharEvent: false, location: wl_kKeyLocationNumPad),
            KeyInfo(code: MacKeyCode.keypad1, key: wl_kKeyKP1, stringRep: "KP 1", suppressCharEvent: false, location: wl_kKeyLocationNumPad),
            KeyInfo(code: MacKeyCode.keypad2, key: wl_kKeyKP2, stringRep: "KP 2", suppressCharEvent: false, location: wl_kKeyLocationNumPad),
            KeyInfo(code: MacKeyCode.keypad3, key: wl_kKeyKP3, stringRep: "KP 3", suppressCharEvent: false, location: wl_kKeyLocationNumPad),
            KeyInfo(code: MacKeyCode.keypad4, key: wl_kKeyKP4, stringRep: "KP 4", suppressCharEvent: false, location: wl_kKeyLocationNumPad),
            KeyInfo(code: MacKeyCode.keypad5, key: wl_kKeyKP5, stringRep: "KP 5", suppressCharEvent: false, location: wl_kKeyLocationNumPad),
            KeyInfo(code: MacKeyCode.keypad6, key: wl_kKeyKP6, stringRep: "KP 6", suppressCharEvent: false, location: wl_kKeyLocationNumPad),
            KeyInfo(code: MacKeyCode.keypad7, key: wl_kKeyKP7, stringRep: "KP 7", suppressCharEvent: false, location: wl_kKeyLocationNumPad),
            KeyInfo(code: MacKeyCode.keypad8, key: wl_kKeyKP8, stringRep: "KP 8", suppressCharEvent: false, location: wl_kKeyLocationNumPad),
            KeyInfo(code: MacKeyCode.keypad9, key: wl_kKeyKP9, stringRep: "KP 9", suppressCharEvent: false, location: wl_kKeyLocationNumPad),

            KeyInfo(code: MacKeyCode.keypadClear, key: wl_kKeyKPClear, stringRep: "KP Clear", suppressCharEvent: true, location: wl_kKeyLocationNumPad),
            KeyInfo(code: MacKeyCode.keypadPlus, key: wl_kKeyKPAdd, stringRep: "KP Add", suppressCharEvent: false, location: wl_kKeyLocationNumPad),
            KeyInfo(code: MacKeyCode.keypadMinus, key: wl_kKeyKPSubtract, stringRep: "KP Subtract", suppressCharEvent: false, location: wl_kKeyLocationNumPad),
            KeyInfo(code: MacKeyCode.keypadDivide, key: wl_kKeyKPDivide, stringRep: "KP Divide", suppressCharEvent: false, location: wl_kKeyLocationNumPad),
            KeyInfo(code: MacKeyCode.keypadMultiply, key: wl_kKeyKPMultiply, stringRep: "KP Multiply", suppressCharEvent: false, location: wl_kKeyLocationNumPad),
            KeyInfo(code: MacKeyCode.keypadEquals, key: wl_kKeyKPEquals, stringRep: "KP Equals", suppressCharEvent: false, location: wl_kKeyLocationNumPad),
            KeyInfo(code: MacKeyCode.keypadDecimal, key: wl_kKeyKPDecimal, stringRep: "KP Decimal", suppressCharEvent: false, location: wl_kKeyLocationNumPad),
            KeyInfo(code: MacKeyCode.keypadEnter, key: wl_kKeyKPEnter, stringRep: "KP Enter", suppressCharEvent: true, location: wl_kKeyLocationNumPad),

            // Arrows
            KeyInfo(code: MacKeyCode.leftArrow, key: wl_kKeyLeftArrow, stringRep: "LeftArrow", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.rightArrow, key: wl_kKeyRightArrow, stringRep: "RightArrow", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.downArrow, key: wl_kKeyDownArrow, stringRep: "DownArrow", suppressCharEvent: true),
            KeyInfo(code: MacKeyCode.upArrow, key: wl_kKeyUpArrow, stringRep: "UpArrow", suppressCharEvent: true),
        ]

        let variableEntries: [KeyInfo] = [
            KeyInfo(code: MacKeyCode.ansiA, key: wl_kKeyA, stringRep: "A", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiB, key: wl_kKeyB, stringRep: "B", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiC, key: wl_kKeyC, stringRep: "C", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiD, key: wl_kKeyD, stringRep: "D", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiE, key: wl_kKeyE, stringRep: "E", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiF, key: wl_kKeyF, stringRep: "F", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiG, key: wl_kKeyG, stringRep: "G", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiH, key: wl_kKeyH, stringRep: "H", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiI, key: wl_kKeyI, stringRep: "I", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiJ, key: wl_kKeyJ, stringRep: "J", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiK, key: wl_kKeyK, stringRep: "K", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiL, key: wl_kKeyL, stringRep: "L", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiM, key: wl_kKeyM, stringRep: "M", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiN, key: wl_kKeyN, stringRep: "N", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiO, key: wl_kKeyO, stringRep: "O", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiP, key: wl_kKeyP, stringRep: "P", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiQ, key: wl_kKeyQ, stringRep: "Q", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiR, key: wl_kKeyR, stringRep: "R", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiS, key: wl_kKeyS, stringRep: "S", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiT, key: wl_kKeyT, stringRep: "T", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiU, key: wl_kKeyU, stringRep: "U", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiV, key: wl_kKeyV, stringRep: "V", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiW, key: wl_kKeyW, stringRep: "W", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiX, key: wl_kKeyX, stringRep: "X", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiY, key: wl_kKeyY, stringRep: "Y", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansiZ, key: wl_kKeyZ, stringRep: "Z", suppressCharEvent: false),

            KeyInfo(code: MacKeyCode.ansi0, key: wl_kKey0, stringRep: "0", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansi1, key: wl_kKey1, stringRep: "1", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansi2, key: wl_kKey2, stringRep: "2", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansi3, key: wl_kKey3, stringRep: "3", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansi4, key: wl_kKey4, stringRep: "4", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansi5, key: wl_kKey5, stringRep: "5", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansi6, key: wl_kKey6, stringRep: "6", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansi7, key: wl_kKey7, stringRep: "7", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansi8, key: wl_kKey8, stringRep: "8", suppressCharEvent: false),
            KeyInfo(code: MacKeyCode.ansi9, key: wl_kKey9, stringRep: "9", suppressCharEvent: false),
        ]

        var byCode: [UInt16: KeyInfo] = [:]
        var byScalar: [UnicodeScalar: KeyInfo] = [:]
        var reverse: [UInt32: KeyInfo] = [:]

        for info in fixedEntries {
            byCode[info.code] = info
            reverse[info.key.rawValue] = info
        }
        for info in variableEntries {
            if let scalar = info.stringRep.unicodeScalars.first {
                byScalar[scalar] = info
            }
            reverse[info.key.rawValue] = info
        }

        self.codeToKeyInfo = byCode
        self.scalarToKeyInfo = byScalar
        self.reverseKeymap = reverse
    }

    func lookup(event: NSEvent) -> KeyInfo? {
        if let fixed = codeToKeyInfo[event.keyCode] {
            return fixed
        }
        if let chars = event.charactersIgnoringModifiers, chars.count == 1,
           let scalar = chars.uppercased().unicodeScalars.first {
            return scalarToKeyInfo[scalar]
        }
        return nil
    }
}

func cocoaToWLModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
    var ret: UInt32 = 0
    if flags.contains(.command) { ret |= wl_kModifierControl.rawValue }
    if flags.contains(.option) { ret |= wl_kModifierAlt.rawValue }
    if flags.contains(.shift) { ret |= wl_kModifierShift.rawValue }
    if flags.contains(.control) { ret |= wl_kModifierMacControl.rawValue }
    return ret
}

func wlToCocoaModifiers(_ modifiers: UInt32) -> NSEvent.ModifierFlags {
    var flags: NSEvent.ModifierFlags = []
    if (modifiers & wl_kModifierControl.rawValue) != 0 { flags.insert(.command) }
    if (modifiers & wl_kModifierAlt.rawValue) != 0 { flags.insert(.option) }
    if (modifiers & wl_kModifierShift.rawValue) != 0 { flags.insert(.shift) }
    if (modifiers & wl_kModifierMacControl.rawValue) != 0 { flags.insert(.control) }
    return flags
}

func modifierFlagForKeyCode(_ keyCode: UInt16) -> NSEvent.ModifierFlags? {
    switch keyCode {
    case MacKeyCode.command, MacKeyCode.rightCommand:
        return .command
    case MacKeyCode.shift, MacKeyCode.rightShift:
        return .shift
    case MacKeyCode.option, MacKeyCode.rightOption:
        return .option
    case MacKeyCode.control, MacKeyCode.rightControl:
        return .control
    case MacKeyCode.capsLock:
        return .capsLock
    case MacKeyCode.function:
        return .function
    default:
        return nil
    }
}
