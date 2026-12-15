import SwiftUI

/// The Mouse pane: what the side buttons do.
///
/// **A pane rather than a section of General, and not because of its length.**
/// Everything else in Settings is a control that answers on the spot — a toggle, a
/// picker, a slider. This is a list you build, it is the only surface here that
/// takes a live event while you are looking at it (Detect), and it is the only one
/// whose setting can be on and correct and still do nothing, because the grant it
/// needs lives behind another switch. Each of those wants room to say so.
///
/// **The Accessibility row is repeated here, not moved.** It is also in General,
/// where it belongs to Focus. Two features need one grant, and a pane that sent
/// people to another pane to find out why nothing fires would be the worse of the
/// two duplications.
struct MousePane: View {
  @State private var mouse = MouseBindingsStore.shared
  @State private var trust = AccessibilityTrust.shared
  @State private var tap = MouseTap.shared

  /// The binding currently waiting to be told which button it is, if any.
  @State private var capturing: UUID?

  var body: some View {
    @Bindable var mouse = mouse

    Form {
      Section {
        Toggle("Drive Armada with your mouse buttons", isOn: $mouse.isEnabled)

        if mouse.isEnabled {
          LabeledContent(HostWindow.grantName) {
            HStack(spacing: 8) {
              Text(trust.isTrusted ? "Allowed" : "Not allowed")
              Button("Open System Settings…") { HostWindow.openAccessibilitySettings() }
                .buttonStyle(.borderless)
            }
          }
          if !trust.isTrusted {
            // The failure this pane exists to make visible: the switch is on, the
            // bindings are right, and macOS is dropping the events before Armada
            // sees them. Nothing in the list below would hint at it.
            Text("Until this is allowed, nothing below will fire.")
              .font(.caption)
              .foregroundStyle(.secondary)
          } else if tap.bindingsWantTap, !tap.isRunning {
            // The same failure with the grant in place: macOS can still refuse to
            // create the tap, and without this line the pane would read as working.
            Text(
              "\(HostWindow.grantName) is allowed, but macOS refused to let Armada listen for the buttons, so nothing below will fire. Quitting and reopening Armada makes it ask again."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
          }
        }
      } footer: {
        // What Armada can see, and what it deliberately leaves alone. A permission
        // with no stated ceiling is the kind people deny — the same reasoning as the
        // Focus grant in General, and the ceiling here is genuinely narrow.
        Text(
          "Armada sees your mouse's middle and extra buttons and the modifiers held with them — never your clicks, your pointer, or your typing. A button pressed on its own is left alone unless a binding below uses it with no modifier. Bindings do nothing while a password field has focus, because macOS hides those presses from every application."
        )
      }

      if mouse.isEnabled {
        Section {
          ForEach($mouse.bindings) { $binding in
            MouseBindingRow(
              binding: $binding,
              isCapturing: capturing == binding.id,
              onDetect: { startCapture(for: binding.id) },
              onCancelDetect: cancelCapture,
              onRemove: {
                if capturing == binding.id { cancelCapture() }
                mouse.remove(binding)
              })
          }

          Button("Add a binding") { mouse.add() }
        } header: {
          Text("Bindings")
        } footer: {
          Text(
            "Back and Forward can also work as one trigger, pressed together or one held while the other is clicked — hold one and click the other repeatedly to walk the fleet. A combo makes Armada hold the first press back until it knows what you meant, which is what the note under such a binding is about.\n\nSending a key is the way out to everything else: bind F13–F20 in another app's own keyboard settings (VS Code, Xcode, anything) and Armada will fire it from a button. macOS itself uses none of them. By default the key arrives with the modifier you held on the button; the action menu can send it with another one, or none. Either way, bind the chord the action shows, such as ⌘F16, rather than the bare key."
          )
        }
      }
    }
    .formStyle(.grouped)
    .navigationTitle("Mouse")
    // A capture left armed would keep the tap running for a button press nobody is
    // waiting for any more.
    .onDisappear(perform: cancelCapture)
    // Nor may it outlive the row it is for: the master switch hides every row without
    // the pane going away, and a row can be removed from under it. Left armed, the tap
    // would swallow the next side-button press for a control nobody can see.
    .onChange(of: mouse.isEnabled) { _, isEnabled in
      if !isEnabled { cancelCapture() }
    }
    .onChange(of: mouse.bindings.map(\.id)) { _, ids in
      if let capturing, !ids.contains(capturing) { cancelCapture() }
    }
  }

  /// Arms the tap for one binding, named by id rather than by a `Binding` into the
  /// array: a row removed or added above it while the tap waits moves the indices, and a
  /// binding captured by position would write the button into whichever row now sits
  /// there.
  private func startCapture(for id: UUID) {
    capturing = id
    MouseTap.shared.beginCapture { button in
      // The answer arrives asynchronously, so everything it relied on is checked
      // again: still enabled, still this capture, and the row still there.
      guard mouse.isEnabled, capturing == id,
        let index = mouse.bindings.firstIndex(where: { $0.id == id })
      else { return }
      mouse.bindings[index].button = button
      capturing = nil
    }
  }

  private func cancelCapture() {
    MouseTap.shared.cancelCapture()
    capturing = nil
  }
}

/// One binding: the trigger, what it does, and a way to delete it.
///
/// **The trigger is one menu, not two pickers side by side.** A pane is about 420pt
/// wide once the settings sidebar has taken its 240, which is not enough for a
/// modifier picker, a button picker, an action picker and a delete button on one
/// line. Folding the two trigger controls into a single menu that displays the chord
/// — "⌥ Button 4 (back)" — spends one control where two would not fit, and reads as
/// the thing it sets rather than as two halves of it.
private struct MouseBindingRow: View {
  @Binding var binding: MouseBinding
  let isCapturing: Bool
  let onDetect: () -> Void
  let onCancelDetect: () -> Void
  let onRemove: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      trigger
      if !isCapturing, let cost = binding.systemCost {
        // What this binding costs outside Armada, said where it is chosen rather than
        // discovered later in a browser.
        Text(cost)
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
  }

  private var trigger: some View {
    HStack(spacing: 8) {
      if isCapturing {
        Text("Press a button…")
          .foregroundStyle(.secondary)
          .frame(minWidth: 150, alignment: .leading)
        Button("Cancel", action: onCancelDetect)
          .buttonStyle(.borderless)
        Spacer(minLength: 0)
      } else {
        Menu {
          // Inline pickers render as checkmarked sections of the menu rather than as
          // submenus, so the whole trigger is set in one press without a hover-walk.
          Picker("Modifier", selection: $binding.modifiers) {
            ForEach(MouseModifiers.allCases) { Text($0.pickerLabel).tag($0) }
          }
          .pickerStyle(.inline)

          Picker("Button", selection: $binding.button) {
            ForEach(MouseBinding.singleButtons, id: \.self) {
              Text(MouseBinding.buttonLabel($0)).tag($0)
            }
            // The button this binding already uses, when it is one the list does not
            // offer — arrived at through Detect, and it has to stay selectable or
            // opening the menu would silently move it to Button 4.
            if !MouseBinding.offeredButtons.contains(binding.button) {
              Text(MouseBinding.buttonLabel(binding.button)).tag(binding.button)
            }
            // The two thumb buttons as one trigger, in the same picker as the buttons
            // themselves: a combo is chosen where a button is, because it is the same
            // question — what does the thumb do.
            Section("Both thumb buttons") {
              ForEach(MouseBinding.combos, id: \.self) {
                Text(MouseBinding.buttonLabel($0)).tag($0)
              }
            }
          }
          .pickerStyle(.inline)

          Divider()
          Button("Detect…", action: onDetect)
        } label: {
          Text(binding.label)
        }
        .frame(minWidth: 150)

        Image(systemName: "arrow.right")
          .font(.caption)
          .foregroundStyle(.tertiary)

        // A menu for the same reason as the trigger's: the key and the modifier it is
        // sent with are one chord, set in one place, and the label reads as that chord.
        // The modifier section is there only for a key; Armada's own commands have no
        // chord to carry one.
        Menu {
          Picker("Action", selection: $binding.action) {
            Section("Armada") {
              ForEach(MouseAction.commands) { Text($0.label).tag($0) }
            }
            Section("Send a key") {
              ForEach(MouseAction.keys) { Text($0.keyName ?? $0.label).tag($0) }
            }
          }
          .pickerStyle(.inline)

          if binding.action.keyCode != nil {
            Picker("Sent with", selection: $binding.sentModifiers) {
              Text("As held (\(binding.modifiers.pickerLabel))")
                .tag(MouseModifiers?.none)
              ForEach(MouseModifiers.allCases) {
                Text($0.pickerLabel).tag(MouseModifiers?.some($0))
              }
            }
            .pickerStyle(.inline)
          }
        } label: {
          Text(binding.actionLabel)
        }
        .frame(minWidth: 150)

        Button(action: onRemove) {
          Image(systemName: "minus.circle")
        }
        .buttonStyle(.borderless)
        .help("Remove this binding")
      }
    }
  }
}
