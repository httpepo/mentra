import AppKit
import Carbon.HIToolbox

/// What a key does while the open island shows the player.
enum PlayerAction: String, CaseIterable, Identifiable {
    case playPause, nextTrack, previousTrack, volumeUp, volumeDown, close
    var id: Self { self }

    var title: String {
        switch self {
        case .playPause: "Play or Pause"
        case .nextTrack: "Next Song"
        case .previousTrack: "Previous Song"
        case .volumeUp: "Volume Up"
        case .volumeDown: "Volume Down"
        case .close: "Close Island"
        }
    }

    var defaultShortcut: KeyShortcut {
        switch self {
        case .playPause: KeyShortcut(key: kVK_Space)
        case .nextTrack: KeyShortcut(key: kVK_RightArrow, modifiers: .command)
        case .previousTrack: KeyShortcut(key: kVK_LeftArrow, modifiers: .command)
        case .volumeUp: KeyShortcut(key: kVK_UpArrow, modifiers: .command)
        case .volumeDown: KeyShortcut(key: kVK_DownArrow, modifiers: .command)
        case .close: KeyShortcut(key: kVK_Escape)
        }
    }

    /// A held volume key keeps stepping the volume. A held Space or arrow acts once.
    var repeatsWhenHeld: Bool { self == .volumeUp || self == .volumeDown }

    /// The action the user's shortcuts give `event`, if any.
    static func bound(to event: NSEvent) -> PlayerAction? {
        allCases.first { Prefs.get(Prefs.playerShortcut($0)).matches(event) }
    }

    /// Gives this action `shortcut`. Two actions never share a shortcut, so an action that had it loses it,
    /// and is returned for Settings to name.
    func bind(_ shortcut: KeyShortcut) -> PlayerAction? {
        let previous = shortcut == .unbound ? nil
            : Self.allCases.first { $0 != self && Prefs.get(Prefs.playerShortcut($0)) == shortcut }
        if let previous { Prefs.set(Prefs.playerShortcut(previous), .unbound) }
        Prefs.set(Prefs.playerShortcut(self), shortcut)
        return previous
    }

    /// What the action does. The island's key monitor and the `key` debug command both run it.
    @MainActor
    func perform(on island: IslandModel) {
        switch self {
        case .playPause: island.hub.nowPlaying.togglePlayPause()
        case .nextTrack: island.hub.nowPlaying.nextTrack()
        case .previousTrack: island.hub.nowPlaying.previousTrack()
        case .volumeUp: island.hub.hud.stepVolume(.up)
        case .volumeDown: island.hub.hud.stepVolume(.down)
        case .close:
            // From the queue, the first press goes back to the song, as the queue button does.
            if island.isShowingQueue { island.isShowingQueue = false } else { island.collapse() }
        }
    }
}

/// A key and the modifiers held with it. `unbound` leaves an action without a shortcut. It is stored as "none",
/// because a missing value means the action's default.
struct KeyShortcut: Hashable {
    /// The virtual key code (`kVK_` in Carbon's Events.h), or nil when unbound.
    private let keyCode: UInt16?
    /// Control, Option, Shift and Command only. Caps Lock, and the flags macOS adds to arrow and function keys,
    /// never count.
    private let modifiers: NSEvent.ModifierFlags

    static let unbound = KeyShortcut(keyCode: nil, modifiers: [])

    init(key: Int, modifiers: NSEvent.ModifierFlags = []) {
        self.init(keyCode: UInt16(key), modifiers: modifiers)
    }

    /// The shortcut a key press makes, for recording it.
    init(_ event: NSEvent) {
        self.init(keyCode: event.keyCode, modifiers: event.modifierFlags)
    }

    private init(keyCode: UInt16?, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        self.modifiers = keyCode == nil ? [] : modifiers.intersection(Self.modifierMask)
    }

    /// Whether `event` presses this key with exactly these modifiers.
    func matches(_ event: NSEvent) -> Bool {
        guard let keyCode, event.type == .keyDown else { return false }
        return event.keyCode == keyCode && event.modifierFlags.intersection(Self.modifierMask) == modifiers
    }

    /// The shortcut as macOS writes it, such as "⌘→", "⌥⇧K", "Space" or "Esc", or "None" when unbound.
    var displayName: String {
        guard let keyCode else { return "None" }
        let symbols = Self.modifierNames.filter { modifiers.contains($0.flag) }.map(\.symbol).joined()
        return symbols + (Self.keyNames[Int(keyCode)] ?? Self.character(typedBy: keyCode) ?? "Key \(keyCode)")
    }

    private static let modifierMask: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    /// Each modifier with its symbol and its stored name, in the order macOS writes them.
    private static let modifierNames: [(flag: NSEvent.ModifierFlags, symbol: String, name: String)] = [
        (.control, "⌃", "control"), (.option, "⌥", "option"), (.shift, "⇧", "shift"), (.command, "⌘", "command"),
    ]

    /// Keys that type no character, or one that reads badly on its own, such as a space.
    private static let keyNames: [Int: String] = {
        var names = [
            kVK_Space: "Space", kVK_Escape: "Esc", kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥",
            kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑",
            kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
            kVK_ANSI_KeypadClear: "⌧", kVK_Help: "Help",
        ]
        let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                            kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
        for (index, key) in functionKeys.enumerated() { names[key] = "F\(index + 1)" }
        return names
    }()

    /// The character the key types on the current keyboard layout, capitalized, such as "K". A shortcut is a
    /// physical key, so a Dvorak user sees the letter that key types for them.
    private static func character(typedBy keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let layoutData = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let layout = Unmanaged<CFData>.fromOpaque(layoutData).takeUnretainedValue() as Data
        var deadKeyState: UInt32 = 0
        var characters = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = layout.withUnsafeBytes { bytes in
            UCKeyTranslate(bytes.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self), keyCode,
                           UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeyState, 4, &length, &characters)
        }
        guard status == noErr else { return nil }
        let text = String(decoding: characters.prefix(length), as: UTF16.self)
        let unprintable: [Unicode.GeneralCategory] = [.control, .privateUse, .spaceSeparator]
        guard !text.isEmpty, !text.unicodeScalars.contains(where: { unprintable.contains($0.properties.generalCategory) })
        else { return nil }
        return text.uppercased()
    }
}

extension KeyShortcut: RawRepresentable, PrefValue {
    /// The modifiers' names and the key code, joined with "+", such as "command+124" or "option+shift+40".
    var rawValue: String {
        guard let keyCode else { return "none" }
        let names = Self.modifierNames.filter { modifiers.contains($0.flag) }.map(\.name)
        return (names + [String(keyCode)]).joined(separator: "+")
    }

    init?(rawValue: String) {
        guard rawValue != "none" else {
            self = .unbound
            return
        }
        var parts = rawValue.split(separator: "+", omittingEmptySubsequences: false)
        guard let keyCode = parts.popLast().flatMap({ UInt16($0) }) else { return nil }
        var modifiers: NSEvent.ModifierFlags = []
        for part in parts {
            guard let modifier = Self.modifierNames.first(where: { $0.name == part }) else { return nil }
            modifiers.insert(modifier.flag)
        }
        self.init(keyCode: keyCode, modifiers: modifiers)
    }
}

extension Prefs {
    static let playerShortcutsEnabled = PrefKey("music.shortcutsEnabled", true)

    static func playerShortcut(_ action: PlayerAction) -> PrefKey<KeyShortcut> {
        PrefKey("music.shortcut.\(action.rawValue)", action.defaultShortcut)
    }
}
