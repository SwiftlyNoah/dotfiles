// The wake-up time's Pick a time: a small alert with a time field (hours and minutes, typed or
// stepped with the arrow keys) and a choice of the next morning only or every morning, for any
// minute the menu's lists don't offer.
import AppKit

@MainActor
enum WakePicker {
  /// Asks for a time, starting on tomorrow only (or every morning) at that choice's time
  /// (RoomMenu.pickerStart). Returns "HH:MM" and the choice, or nil when canceled.
  static func ask(_ wake: RoomNow.WakeTime?, tomorrow: Bool) -> (at: String, tomorrow: Bool)? {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    func date(_ hhmm: String) -> Date {
      let m = Room.minutes(hhmm) ?? 8 * 60
      return calendar.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: .now) ?? .now
    }

    let picker = NSDatePicker()
    picker.datePickerStyle = .textFieldAndStepper
    picker.datePickerElements = .hourMinute
    picker.calendar = calendar
    picker.timeZone = calendar.timeZone
    picker.locale = Locale(identifier: "en_US")
    picker.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize + 2, weight: .regular)
    picker.dateValue = date(RoomMenu.pickerStart(wake, tomorrow: tomorrow))
    picker.sizeToFit()

    // Switching between the two moves the time to the one set for that choice.
    let choice = NSSegmentedControl(labels: ["Tomorrow only", "Every morning"], trackingMode: .selectOne, target: nil, action: nil)
    choice.selectedSegment = tomorrow ? 0 : 1
    let follow = Follow { picker.dateValue = date(RoomMenu.pickerStart(wake, tomorrow: choice.selectedSegment == 0)) }
    choice.target = follow
    choice.action = #selector(Follow.changed)

    let stack = NSStackView(views: [choice, picker])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 10
    stack.frame = NSRect(origin: .zero, size: stack.fittingSize)

    let alert = NSAlert()
    alert.messageText = "Wake-up time"
    alert.informativeText = "Tomorrow only goes back to the usual time after that morning."
    alert.accessoryView = stack
    alert.addButton(withTitle: "Set")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = picker
    NSApp.activate()
    let answer = alert.runModal()
    withExtendedLifetime(follow) {}
    guard answer == .alertFirstButtonReturn else { return nil }
    let parts = calendar.dateComponents([.hour, .minute], from: picker.dateValue)
    return (Room.hhmm((parts.hour ?? 0) * 60 + (parts.minute ?? 0)), choice.selectedSegment == 0)
  }

  /// The segmented control's target, which runs a closure.
  private final class Follow: NSObject {
    let body: @MainActor () -> Void
    init(_ body: @escaping @MainActor () -> Void) { self.body = body }
    @MainActor @objc func changed() { body() }
  }
}
