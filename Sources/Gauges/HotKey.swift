import Carbon.HIToolbox
import Foundation

/// A keyboard shortcut that works in every app: Control, Option and W, for wish.
/// macOS delivers it without any permission, and GaugeMage sees no other key.
final class HotKey {
  static let label = "⌃⌥W"
  static var enabled: Bool { UserDefaults.standard.object(forKey: "wishShortcut") as? Bool ?? true }
  private var key: EventHotKeyRef?, handler: EventHandlerRef?
  private let action: () -> Void
  init(_ action: @escaping () -> Void) {
    self.action = action
    var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetEventDispatcherTarget(),
      { _, _, context in
        guard let context else { return OSStatus(eventNotHandledErr) }
        Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue().action()
        return noErr
      }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
    update()
  }
  /// Follows the switch in Settings.
  func update() {
    if let key { UnregisterEventHotKey(key) }
    key = nil
    guard Self.enabled else { return }
    let id = EventHotKeyID(signature: OSType(0x474D_4147), id: 1)
    RegisterEventHotKey(UInt32(kVK_ANSI_W), UInt32(controlKey | optionKey), id, GetEventDispatcherTarget(), 0, &key)
  }
  deinit {
    if let key { UnregisterEventHotKey(key) }
    if let handler { RemoveEventHandler(handler) }
  }
}
