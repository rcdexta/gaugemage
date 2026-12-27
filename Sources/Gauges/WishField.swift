import AppKit
import SwiftUI

/// The field for a wish. It takes the focus when it appears, and sends the keys of the list below it.
struct WishField: NSViewRepresentable {
  let text: String
  let type: (String) -> Void
  let completion: () -> String?
  let move: (Int) -> Bool
  let submit: () -> Void
  /// Returns false when there is nothing to clear, so Escape closes the panel.
  let dismiss: () -> Bool

  final class Field: NSTextField {
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      DispatchQueue.main.async { [weak self] in
        guard let self, let window = self.window, window.isVisible, self.currentEditor() == nil else { return }
        window.makeFirstResponder(self)
      }
    }
  }
  final class Coordinator: NSObject, NSTextFieldDelegate {
    var input: WishField
    init(_ input: WishField) { self.input = input }
    func controlTextDidChange(_ notification: Notification) {
      guard let field = notification.object as? NSTextField else { return }
      input.type(field.stringValue)
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
      guard !textView.hasMarkedText() else { return false }
      switch command {
      case #selector(NSResponder.insertTab(_:)):
        guard let suggestion = input.completion() else { return false }
        textView.insertText(suggestion, replacementRange: NSRange(location: 0, length: textView.string.utf16.count))
        return true
      case #selector(NSResponder.insertNewline(_:)):
        input.submit()
        return true
      case #selector(NSResponder.moveUp(_:)): return input.move(-1)
      case #selector(NSResponder.moveDown(_:)): return input.move(1)
      case #selector(NSResponder.cancelOperation(_:)): return input.dismiss()
      default: return false
      }
    }
  }
  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeNSView(context: Context) -> Field {
    let field = Field()
    field.placeholderString = "What do you wish you could see?"
    field.setAccessibilityLabel("What do you wish you could see?")
    field.isBezeled = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.font = .systemFont(ofSize: 14)
    field.cell?.isScrollable = true
    field.cell?.wraps = false
    field.delegate = context.coordinator
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return field
  }
  func updateNSView(_ field: Field, context: Context) {
    context.coordinator.input = self
    if field.stringValue != text { field.stringValue = text }
  }
}
