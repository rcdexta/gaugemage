import AppKit
import SwiftUI

/// Let the field editor dispatch ordinary text input and palette navigation separately.
struct WishField: NSViewRepresentable {
  @Binding var text: String
  let monospaced: Bool
  let focusRequest: Int
  let completion: () -> String?
  let activate: () -> Void
  let move: (Int) -> Bool
  let submit: () -> Void
  let dismiss: () -> Bool

  final class Field: NSTextField {
    var activate: (() -> Void)?
    override func mouseDown(with event: NSEvent) {
      super.mouseDown(with: event)
      activate?()
    }
    override func becomeFirstResponder() -> Bool {
      let accepted = super.becomeFirstResponder()
      if accepted && NSApp.currentEvent?.type == .keyDown { activate?() }
      return accepted
    }
  }
  final class Coordinator: NSObject, NSTextFieldDelegate {
    var input: WishField
    var lastFocusRequest: Int
    init(_ input: WishField) {
      self.input = input
      lastFocusRequest = input.focusRequest
    }
    func controlTextDidChange(_ notification: Notification) {
      guard let field = notification.object as? NSTextField else { return }
      input.text = field.stringValue
      input.activate()
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool
    {
      guard !textView.hasMarkedText() else { return false }
      if command == #selector(NSResponder.insertTab(_:)), let suggestion = input.completion() {
        textView.insertText(
          suggestion, replacementRange: NSRange(location: 0, length: textView.string.utf16.count))
        return true
      }
      if command == #selector(NSResponder.insertNewline(_:)) {
        input.submit()
        return true
      }
      if command == #selector(NSResponder.moveUp(_:)) { return input.move(-1) }
      if command == #selector(NSResponder.moveDown(_:)) { return input.move(1) }
      if command == #selector(NSResponder.cancelOperation(_:)) { return input.dismiss() }
      return false
    }
  }
  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeNSView(context: Context) -> Field {
    let field = Field()
    field.placeholderString = "What do you wish you could see?"
    field.setAccessibilityLabel("What do you wish you could see?")
    field.isEditable = true
    field.isSelectable = true
    field.bezelStyle = .roundedBezel
    field.isBezeled = true
    field.delegate = context.coordinator
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return field
  }
  func updateNSView(_ field: Field, context: Context) {
    context.coordinator.input = self
    let font: NSFont = monospaced ? .monospacedSystemFont(ofSize: 12, weight: .regular) : .systemFont(ofSize: 13)
    if field.font != font { field.font = font }
    field.activate = activate
    if context.coordinator.lastFocusRequest != focusRequest {
      context.coordinator.lastFocusRequest = focusRequest
      DispatchQueue.main.async { [weak field] in
        if let field { field.window?.makeFirstResponder(field) }
      }
    }
    if field.stringValue != text { field.stringValue = text }
  }
}
