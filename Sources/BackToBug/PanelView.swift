import AVFoundation
import Carbon
import ReplayCore
import SwiftUI

private enum Theme {
  static let accent = Color(nsColor: .systemBlue)
  static let link = Color(nsColor: .linkColor)
  static let success = Color(nsColor: .systemGreen)
  static let card = Color(nsColor: .controlBackgroundColor)
  static let border = Color.primary.opacity(0.08)
}

struct PanelView: View {
  @ObservedObject var model: AppModel
  @State private var showsSettings = false

  var body: some View {
    Group {
      if showsSettings {
        SettingsView(model: model) { showsSettings = false }
      } else {
        dashboard
      }
    }
    .frame(width: 400, height: model.panelHeight)
    .background(.regularMaterial)
    .tint(Theme.accent)
    .onAppear {
      model.refreshDisplays()
      Task { await model.refreshClips() }
    }
  }

  private var dashboard: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 8) {
        Image(systemName: "arrow.uturn.backward")
          .font(.system(size: 14, weight: .semibold))
          .foregroundStyle(.white)
          .frame(width: 24, height: 24)
          .background(Theme.accent.gradient, in: RoundedRectangle(cornerRadius: 7))
          .accessibilityHidden(true)
        Text("Back to Bug").font(.headline)
        Spacer()
        Circle().fill(model.state == .recording ? Theme.success : Color.secondary)
          .frame(width: 8, height: 8)
        Text(model.state.label).font(.system(size: 12, weight: .medium))
      }

      if model.state == .permission {
        permissionCard
      } else if model.recordings.count > 1 {
        displayBuffers
      } else {
        bufferCard
        displayControls
      }

      if let message = model.errorMessage {
        HStack(alignment: .top, spacing: 8) {
          Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            .accessibilityHidden(true)
          ScrollView {
            Text(message).font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading)
          }.frame(maxHeight: 50)
          Button {
            model.errorMessage = nil
          } label: {
            Image(systemName: "xmark").frame(width: 20, height: 20)
          }
          .buttonStyle(.borderless).accessibilityLabel("Dismiss error")
        }
        .padding(10).background(.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
      }

      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Text("Recent replays").font(.headline)
          Spacer()
          Button(action: model.openFolder) {
            Label("Open folder", systemImage: "folder")
          }.font(.system(size: 12)).buttonStyle(.borderless).foregroundStyle(Theme.link)
        }
        if model.clips.isEmpty {
          VStack(spacing: 8) {
            Image(systemName: "play.rectangle.on.rectangle").font(.system(size: 24))
              .foregroundStyle(.secondary).accessibilityHidden(true)
            Text("No saved replays yet").font(.system(size: 12, weight: .medium))
            Text("Save a replay when you find a bug.").font(.system(size: 11))
              .foregroundStyle(.secondary)
          }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          ScrollView {
            VStack(spacing: 0) {
              ForEach(model.clips) { clip in
                let latest = clip.id == model.clips.first?.id
                if !latest { Divider() }
                ReplayRow(clip: clip, latest: latest) { model.onEdit?(clip.url) }
                  .id(clip)
                  .padding(.vertical, 6)
              }
            }
          }.scrollIndicators(.automatic)
        }
      }.frame(maxHeight: .infinity)

      Divider()
      HStack(spacing: 12) {
        Button {
          showsSettings = true
        } label: {
          Label("Settings", systemImage: "gearshape")
        }.disabled(model.isBusy)
        Spacer()
        Text(
          "v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.3.0")"
        )
        .font(.system(size: 10)).foregroundStyle(.secondary)
        Spacer()
        Button {
          NSApp.terminate(nil)
        } label: {
          Label("Quit", systemImage: "power")
        }
      }.font(.system(size: 12)).buttonStyle(.borderless).foregroundStyle(.secondary)
    }.padding(16)
  }

  @ViewBuilder private var displayBuffers: some View {
    VStack(alignment: .leading, spacing: 10) {
      ScrollView {
        VStack(spacing: 8) {
          ForEach(model.recordings, id: \.id) { recording in
            HStack {
              Image(systemName: "display").foregroundStyle(.secondary)
              VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                  Text(model.displayTitle(recording.id)).lineLimit(1).fontWeight(.semibold)
                    .truncationMode(.middle).help(model.displayTitle(recording.id))
                  if recording.id == model.settings.displayID && model.shortcutAvailable {
                    Text(model.settings.shortcutLabel).font(.caption).foregroundStyle(.secondary)
                  }
                  Spacer(minLength: 0)
                  Text(clock(recording.bufferedSeconds)).monospacedDigit().fixedSize()
                }
                HStack {
                  bufferProgress(recording.bufferedSeconds)
                  if let status = displayStatus(recording) {
                    Text(status).font(.caption).foregroundStyle(.secondary).fixedSize()
                  }
                }
              }
              Button("Save") { Task { await model.saveReplays([recording]) } }
                .disabled(model.isSaving || recording.bufferedSeconds <= 0)
                .keyboardShortcut(
                  recording.id == model.settings.displayID
                    ? KeyboardShortcut("s", modifiers: .command) : nil
                )
                .accessibilityLabel("Save replay from \(model.displayTitle(recording.id))")
            }.frame(height: 36)
          }
        }
      }.frame(height: CGFloat(min(model.recordings.count, 3)) * 44 - 8)
      Button {
        Task { await model.saveReplays(model.recordings.filter { $0.bufferedSeconds > 0 }) }
      } label: {
        Label(
          model.isSaving ? "Saving…" : "Save all available replays",
          systemImage: "square.and.arrow.down"
        )
        .fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 26)
      }
      .buttonStyle(.borderedProminent).controlSize(.large)
      .disabled(model.isSaving || !model.recordings.contains(where: { $0.bufferedSeconds > 0 }))
    }.padding(12).card()
    HStack {
      Text(model.savedMessage ?? "Separate MP4 per display")
        .font(.system(size: 12)).foregroundStyle(.secondary)
      Spacer()
      pauseButton
    }
  }

  private func displayStatus(_ recording: DisplayRecording) -> String? {
    guard recording.state == .recording else { return recording.state.label }
    if let age = recording.quietSeconds {
      return recording.bufferedSeconds > 0 ? "Last video \(age)s ago" : "Waiting for video…"
    }
    return recording.bufferContainsGap ? "Gap omitted" : nil
  }

  private var pauseButton: some View {
    let active = model.state.wantsCapture
    let pause = model.recordings.count > 1 ? "Pause & clear all" : "Pause & clear"
    return Button(action: model.toggleRecording) {
      Label(active ? pause : "Resume", systemImage: active ? "pause.fill" : "play.fill")
        .font(.system(size: 12, weight: .semibold)).frame(minHeight: 20)
    }
    .buttonStyle(.bordered).fixedSize()
    .help(active ? "Pause recording and clear all buffers" : "Resume recording with a fresh buffer")
  }

  private var displayControls: some View {
    VStack(alignment: .leading, spacing: 5) {
      if model.showsDisplaySwitcher {
        ScrollView {
          LazyVGrid(columns: [GridItem(), GridItem()], spacing: 4) {
            ForEach(model.displayRows) { row in
              Button {
                Task { await model.selectDisplay(row.id) }
              } label: {
                Label(row.title, systemImage: row.isTarget ? "checkmark.circle.fill" : "display")
                  .lineLimit(1).truncationMode(.middle)
                  .fontWeight(row.isTarget ? .semibold : .regular)
                  .foregroundStyle(row.isTarget ? Theme.link : Color.primary)
                  .frame(maxWidth: .infinity, minHeight: 26)
                  .background(
                    row.isTarget ? Theme.card : Color.clear, in: RoundedRectangle(cornerRadius: 6)
                  )
                  .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .disabled(model.isSaving || model.isSwitchingDisplay)
              .help(row.title)
              .accessibilityValue(row.caption ?? "")
              .accessibilityAddTraits(row.isTarget ? .isSelected : [])
            }
          }.padding(2)
        }
        .frame(height: model.switcherHeight)
        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        if model.targetUnavailable {
          Text("Selected display unavailable. Choose another or wait for it to return.")
            .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
        Text(
          model.state.wantsCapture
            ? "Switching display clears the buffer." : "Choosing a display starts fresh."
        )
        .foregroundStyle(.secondary)
      } else {
        Label(model.displayName, systemImage: "display").fontWeight(.medium)
          .lineLimit(1).truncationMode(.middle).help(model.displayName)
      }
      HStack {
        Text("\(model.settings.quality.maximumDimension) px · \(model.settings.fps) fps · No audio")
        if model.showsDisplaySwitcher && model.settings.displayID == 0 {
          Spacer()
          Text("Follows main display")
        }
      }.foregroundStyle(.secondary)
    }.font(.system(size: 12))
  }

  private func bufferProgress(_ seconds: Double) -> some View {
    let total = Double(model.settings.duration)
    return ProgressView(value: min(seconds, total), total: total)
      .progressViewStyle(.linear)
      .accessibilityLabel("Replay buffer")
      .accessibilityValue("\(Int(seconds)) of \(model.settings.duration) seconds")
  }

  private var bufferCard: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(clock(model.bufferedSeconds))
          .font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit()
        Text("/ \(clock(Double(model.settings.duration)))").foregroundStyle(.secondary)
        Spacer()
        pauseButton
      }
      bufferProgress(model.bufferedSeconds)
      if model.state == .recording, let recording = model.recordings.first,
        let status = displayStatus(recording)
      {
        Text(status).font(.caption).foregroundStyle(.secondary)
      }
      Button(action: model.saveReplay) {
        HStack(spacing: 8) {
          if model.isSaving {
            ProgressView().controlSize(.small)
          } else {
            Image(systemName: model.savedMessage == nil ? "square.and.arrow.down" : "checkmark")
          }
          Text(saveButtonTitle)
            .fontWeight(.semibold)
          Spacer()
          if model.shortcutAvailable {
            Text(model.settings.shortcutLabel).font(.system(size: 11, weight: .medium))
              .padding(.horizontal, 6).padding(.vertical, 3)
              .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 4))
          }
        }.font(.system(size: 13)).frame(maxWidth: .infinity, minHeight: 26)
      }
      .buttonStyle(.borderedProminent).controlSize(.large).disabled(!model.canSave)
      .keyboardShortcut("s", modifiers: .command)
      if !model.shortcutAvailable {
        Text("Shortcut unavailable. Choose another in Settings.")
          .font(.system(size: 11)).foregroundStyle(.orange)
      }
    }.padding(12).card()
  }

  private var saveButtonTitle: String {
    if model.isSaving { return "Saving replay…" }
    if let message = model.savedMessage { return message }
    guard model.canSave else { return "Save replay" }
    if model.quietSeconds != nil || model.bufferContainsGap { return "Save buffered replay" }
    return "Save last \(replayLengthLabel(model.bufferedSeconds))"
  }

  private var permissionCard: some View {
    VStack(spacing: 10) {
      Image(systemName: "display.badge.checkmark").font(.largeTitle).foregroundStyle(Theme.accent)
      Text("Allow screen access")
        .font(.system(size: 17, weight: .semibold))
      Text(
        "Back to Bug keeps a rolling replay in memory. Only replays you save are written to disk."
      )
      .font(.system(size: 12)).foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
      Button {
        Task { await model.start(requestAccess: true) }
      } label: {
        Text("Enable screen recording").frame(maxWidth: .infinity, minHeight: 24)
      }.buttonStyle(.borderedProminent).controlSize(.large)
      Button("Open System Settings", action: model.openPermissions)
        .font(.system(size: 11)).buttonStyle(.borderless).foregroundStyle(Theme.link)
    }.multilineTextAlignment(.center).padding(16).card()
  }

  private func clock(_ value: Double) -> String {
    let seconds = max(0, Int(value))
    return String(format: "%02d:%02d", seconds / 60, seconds % 60)
  }
}

private struct ReplayRow: View {
  let clip: SavedClip
  let latest: Bool
  let edit: () -> Void
  @State private var durationLabel: String?
  @State private var thumbnail: CGImage?

  private var metadata: String {
    let name = clip.url.deletingPathExtension().lastPathComponent
    return [
      name.contains(" edited ") ? "Edited copy" : nil,
      name.components(separatedBy: " — ").dropFirst().first,
      durationLabel,
      ByteCountFormatter.string(fromByteCount: Int64(clip.bytes), countStyle: .file),
    ].compactMap { $0 }.joined(separator: " · ")
  }

  var body: some View {
    HStack(spacing: 12) {
      Button {
        NSWorkspace.shared.open(clip.url)
      } label: {
        ZStack {
          if let thumbnail {
            Image(decorative: thumbnail, scale: 1).resizable().scaledToFill()
          }
          if latest || thumbnail == nil {
            Image(systemName: "play.fill").foregroundStyle(.white)
              .frame(width: 32, height: 32).background(.black.opacity(0.6), in: Circle())
          }
        }
        .frame(width: latest ? 160 : 52, height: latest ? 90 : 32)
        .background(Theme.accent.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 7))
      }
      .help("Click to play or drag the MP4 to attach it")
      .accessibilityLabel("Play replay from \(clip.date.formatted())")
      let layout =
        latest
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        : AnyLayout(HStackLayout(spacing: 8))
      layout {
        details
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
          .onTapGesture { NSWorkspace.shared.open(clip.url) }
        actions
      }
    }
    .buttonStyle(.plain)
    .onDrag {
      guard ReplayEdit.isReplayFile(clip.url) else { return NSItemProvider() }
      return NSItemProvider(contentsOf: clip.url) ?? NSItemProvider()
    }
    .task {
      guard let asset = try? ReplayEdit.localAsset(for: clip.url) else { return }
      guard let duration = try? await asset.load(.duration), duration.isNumeric, duration > .zero
      else { return }
      durationLabel = replayLengthLabel(duration.seconds, width: .abbreviated)
      let generator = AVAssetImageGenerator(asset: asset)
      generator.maximumSize = CGSize(width: 320, height: 180)
      generator.appliesPreferredTrackTransform = true
      thumbnail = try? await generator.image(at: CMTimeMultiplyByFloat64(duration, multiplier: 0.9))
        .image
    }
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(
        clip.date,
        format: .dateTime.month(.abbreviated).day().hour().minute().second()
      )
      .font(.system(size: 12, weight: .semibold)).lineLimit(1)
      Text(metadata).font(.system(size: 11)).foregroundStyle(.secondary)
        .lineLimit(latest ? 2 : 1).truncationMode(.middle).help(metadata)
    }
  }

  private var actions: some View {
    HStack(spacing: 6) {
      Button(action: edit) {
        if latest {
          Label("Edit", systemImage: "crop").fontWeight(.semibold)
            .padding(.horizontal, 10).frame(height: 26)
            .foregroundStyle(Theme.link)
            .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 7))
        } else {
          Image(systemName: "crop").frame(width: 28, height: 28)
        }
      }.accessibilityLabel("Trim and crop replay").help("Trim & Crop…")
      Button {
        NSWorkspace.shared.activateFileViewerSelecting([clip.url])
      } label: {
        Image(systemName: "folder").frame(width: 28, height: 28)
      }.accessibilityLabel("Show replay in Finder").help("Show in Finder")
    }.buttonStyle(.borderless).foregroundStyle(.secondary)
  }
}

extension View {
  fileprivate func card() -> some View {
    background(Theme.card.opacity(0.8), in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border, lineWidth: 1))
  }
}

struct SettingsView: View {
  @ObservedObject var model: AppModel
  let close: () -> Void
  @State private var draft: AppSettings
  @State private var durationText: String
  @State private var draftLoginEnabled: Bool
  @State private var shortcutRejected = false
  private enum Section: String, CaseIterable {
    case capture = "Capture"
    case saving = "Saving"
    case general = "General"
  }
  @State private var section: Section = .capture
  @State private var recordingShortcut = false
  @State private var shortcutMonitor: Any?
  @State private var applying = false

  init(model: AppModel, close: @escaping () -> Void) {
    self.model = model
    self.close = close
    _draft = State(initialValue: model.settings)
    _durationText = State(initialValue: model.settings.duration.formatted(.number.grouping(.never)))
    _draftLoginEnabled = State(initialValue: model.loginEnabled)
  }

  private var validDuration: Int? {
    let scanner = Scanner(string: durationText)
    guard let seconds = scanner.scanInt(), scanner.isAtEnd, (5...600).contains(seconds) else {
      return nil
    }
    return seconds
  }

  var body: some View {
    let duration = validDuration
    let presets = [15, 30, 60, 120, 300]
    let presetSelection = Binding(
      get: { duration },
      set: { if let seconds = $0 { durationText = seconds.formatted(.number.grouping(.never)) } }
    )
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Button(action: close) { Image(systemName: "chevron.left") }
          .buttonStyle(.plain).accessibilityLabel("Back").disabled(applying)
        Text("Settings").font(.headline)
      }
      Picker("Settings", selection: $section) {
        ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }
      .labelsHidden().pickerStyle(.segmented).disabled(applying)
      .onChange(of: section) { stopShortcutRecording() }
      ScrollView {
        switch section {
        case .capture:
          VStack(alignment: .leading, spacing: 10) {
            settingsRow("Replay length") {
              TextField("Seconds", text: $durationText)
                .multilineTextAlignment(.trailing).frame(width: 64).textFieldStyle(.roundedBorder)
                .accessibilityLabel("Replay length in seconds")
              Text("sec").foregroundStyle(.secondary)
            }
            Picker("Replay length presets", selection: presetSelection) {
              ForEach(presets, id: \.self) { seconds in
                Text(seconds < 60 ? "\(seconds)s" : "\(seconds / 60)m").tag(Optional(seconds))
              }
              if !presets.contains(where: { $0 == duration }) {
                Text("Custom").tag(duration)
              }
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: .infinity)
              .accessibilityLabel("Replay length presets")
            Divider()
            settingsRow("Record displays") {
              Menu {
                Button {
                  draft.selectDisplays([], mainID: CGMainDisplayID())
                } label: {
                  if draft.displayID == 0 {
                    Label("Follow main display", systemImage: "checkmark")
                  } else {
                    Text("Follow main display")
                  }
                }
                Divider()
                ForEach(displayChoices, id: \.self) { id in
                  Toggle(
                    model.displayTitle(id),
                    isOn: Binding(
                      get: { draft.recordingDisplayIDs.contains(id) },
                      set: { enabled in
                        var selected = Set(draft.recordingDisplayIDs)
                        if enabled { selected.insert(id) } else { selected.remove(id) }
                        draft.selectDisplays(selected, mainID: CGMainDisplayID())
                      })
                  )
                  .toggleStyle(.automatic)
                  .disabled(draft.recordingDisplayIDs == [id])
                }
                if model.displays.count > 1 {
                  Divider()
                  Button("Select all connected displays") {
                    draft.selectDisplays(
                      Set(draft.recordingDisplayIDs + model.displays.map(\.id)),
                      mainID: CGMainDisplayID())
                  }
                }
              } label: {
                Text(displaySelectionTitle)
              }
              .frame(width: 190)
              .accessibilityLabel("Record displays, \(displaySelectionTitle)")
            }
            if draft.recordingDisplayIDs.count > 1 {
              settingsRow("Default save display") {
                Picker(
                  "Default save display",
                  selection: Binding(
                    get: { draft.displayID }, set: { draft.selectPrimaryDisplay($0) })
                ) {
                  ForEach(draft.recordingDisplayIDs.sorted(), id: \.self) { id in
                    Text(model.displayTitle(id)).tag(id)
                  }
                }.labelsHidden().frame(width: 190)
              }
            }
          }.padding(12).card().padding(.bottom, 10)
          VStack(alignment: .leading, spacing: 10) {
            settingsRow("Quality") {
              Picker("Quality", selection: $draft.quality) {
                ForEach(CaptureQuality.allCases) {
                  Text("\($0.title) · \($0.maximumDimension) px").tag($0)
                }
              }.labelsHidden().frame(width: 190, alignment: .trailing)
            }
            settingsRow("Frame rate") {
              Picker("Frame rate", selection: $draft.fps) {
                ForEach([15, 30, 60], id: \.self) { Text("\($0) fps").tag($0) }
              }.labelsHidden().frame(width: 190, alignment: .trailing)
            }
            Divider()
            settingsRow("Include cursor") {
              Toggle("Include cursor", isOn: $draft.showsCursor).labelsHidden()
            }
            if #available(macOS 15, *) {
              settingsRow("Highlight mouse clicks") {
                Toggle("Highlight mouse clicks", isOn: $draft.showsClicks).labelsHidden()
              }
            }
            Text(
              "Replay buffers share up to 512 MiB. More displays or higher quality can shorten the available replay."
            )
            .font(.system(size: 11)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
          }.padding(14).card()

        case .saving:
          VStack(alignment: .leading, spacing: 12) {
            settingsRow("Global shortcut") {
              Button(recordingShortcut ? "Press shortcut…" : draft.shortcutLabel) {
                beginShortcutRecording()
              }.buttonStyle(.bordered)
                .accessibilityLabel(
                  "Global shortcut, \(recordingShortcut ? "press a shortcut" : draft.shortcutLabel)"
                )
                .help("Use Command or Control with a key. Escape cancels.")
            }
            if shortcutRejected {
              Text("Shortcut unavailable. Choose another combination.")
                .font(.system(size: 11)).foregroundStyle(.red)
            }
            Text("Use ⌘ or ⌃ with a key. Esc cancels.")
              .font(.system(size: 11)).foregroundStyle(.secondary)
            Divider()
            settingsRow("Save location") {
              Button("Choose…", action: chooseFolder).buttonStyle(.bordered)
            }
            Label(URL(fileURLWithPath: draft.folderPath).lastPathComponent, systemImage: "folder")
              .lineLimit(1).truncationMode(.middle)
            Text(draft.folderPath).font(.system(size: 11)).foregroundStyle(.secondary)
              .lineLimit(2).truncationMode(.middle).help(draft.folderPath)
          }.padding(14).card()

        case .general:
          VStack(alignment: .leading, spacing: 14) {
            settingsRow("Start recording when app opens") {
              Toggle("Start recording when app opens", isOn: $draft.autoStart).labelsHidden()
            }
            settingsRow("Allow script control") {
              Toggle("Allow script control", isOn: $draft.scriptControlEnabled).labelsHidden()
            }
            Text("Local programs running as you can start or pause recording and save replays.")
              .font(.system(size: 11)).foregroundStyle(.secondary)
            settingsRow("Launch at login") {
              Toggle("Launch at login", isOn: $draftLoginEnabled).labelsHidden()
            }
          }.padding(14).card()
        }
      }.id(section).font(.system(size: 12)).toggleStyle(.switch).controlSize(.small)
        .disabled(applying)
      if duration == nil {
        Text("Enter a length from 5 to 600 seconds in Capture.").font(.caption).foregroundStyle(
          .red)
      } else {
        Text("Changing capture settings starts a fresh buffer.").font(.caption).foregroundStyle(
          .secondary)
      }
      Divider()
      HStack {
        Button("Cancel", action: close).buttonStyle(.bordered).disabled(applying)
          .keyboardShortcut(.cancelAction)
        Spacer()
        Button {
          guard let duration else { return }
          draft.duration = duration
          stopShortcutRecording()
          applying = true
          Task {
            guard await model.apply(draft) else {
              applying = false
              shortcutRejected = true
              section = .saving
              return
            }
            if draftLoginEnabled != model.loginEnabled {
              model.setLoginEnabled(draftLoginEnabled)
            }
            close()
          }
        } label: {
          HStack(spacing: 6) {
            if applying { ProgressView().controlSize(.small) }
            Text(applying ? "Applying…" : "Save changes").fontWeight(.semibold)
          }
        }.buttonStyle(.borderedProminent)
          .disabled(applying || recordingShortcut || duration == nil)
          .keyboardShortcut(.defaultAction)
      }.controlSize(.large)
    }
    .padding(16)
    .onDisappear { stopShortcutRecording() }
  }

  private var displaySelectionTitle: String {
    if draft.displayID == 0 { return "Follow main display" }
    let selected = draft.recordingDisplayIDs
    if selected.count == 1 { return model.displayTitle(draft.displayID) }
    return Set(selected) == Set(model.displays.map(\.id))
      ? "All \(selected.count) displays" : "\(selected.count) displays"
  }

  private var displayChoices: [UInt32] {
    let connected = model.displays.map(\.id)
    let missing = draft.recordingDisplayIDs.filter { $0 != 0 && !connected.contains($0) }
    return connected + missing
  }

  private func settingsRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content)
    -> some View
  {
    HStack(spacing: 8) {
      Text(title)
      Spacer(minLength: 8)
      content()
    }
  }

  private func chooseFolder() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.allowsMultipleSelection = false
    panel.message = "Choose where Back to Bug saves your replays."
    panel.directoryURL = URL(fileURLWithPath: draft.folderPath)
    panel.begin { response in
      if response == .OK, let url = panel.url { draft.folderPath = url.path }
    }
  }

  private func beginShortcutRecording() {
    guard !recordingShortcut else { return }
    recordingShortcut = true
    shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      if event.keyCode == 53 {
        stopShortcutRecording()
        return nil
      }
      let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
      guard flags.contains(.command) || flags.contains(.control) else {
        NSSound.beep()
        return nil
      }
      var modifiers: UInt32 = 0
      if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
      if flags.contains(.control) { modifiers |= UInt32(controlKey) }
      if flags.contains(.option) { modifiers |= UInt32(optionKey) }
      if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
      shortcutRejected = false
      draft.shortcutKey = UInt32(event.keyCode)
      draft.shortcutModifiers = modifiers
      stopShortcutRecording()
      return nil
    }
  }

  private func stopShortcutRecording() {
    if let shortcutMonitor { NSEvent.removeMonitor(shortcutMonitor) }
    shortcutMonitor = nil
    recordingShortcut = false
  }
}
