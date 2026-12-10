import SwiftUI

/// Opens caregiver settings. When the optional gate is on, it needs a 3-second press-and-hold
/// (an accidental-tap guard, not a password).
struct CaregiverButton: View {
    @Environment(AppModel.self) private var app
    var compact = false
    var action: (() -> Void)? = nil

    @State private var holding = false
    @State private var progress: CGFloat = 0

    private var gated: Bool { app.haven.settings.caregiverGate && !app.caregiverUnlocked }

    var body: some View {
        let label = HStack(spacing: 8) {
            ZStack {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 20, weight: .bold))
                if gated {
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(Palette.gold, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 36, height: 36)
                }
            }
            .frame(width: 36, height: 36)
            if !compact {
                Text(gated ? "Caregiver (hold)" : "Caregiver")
                    .font(.rounded(17, .bold))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, compact ? 10 : 16)
        .frame(height: compact ? 50 : 54)
        .background(Capsule().fill(Color.black.opacity(0.22)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.35)))

        Group {
            if gated {
                label
                    .onLongPressGesture(minimumDuration: 3, maximumDistance: 40, perform: {
                        progress = 0
                        app.caregiverUnlocked = true
                        SoundEngine.shared.ui(.bell, midi: 79)
                        open()
                    }, onPressingChanged: { pressing in
                        if pressing {
                            withAnimation(.linear(duration: 3)) { progress = 1 }
                        } else {
                            withAnimation(.easeOut(duration: 0.2)) { progress = 0 }
                        }
                    })
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("Caregiver settings")
                    .accessibilityHint("Press and hold for three seconds")
                    .accessibilityAction(named: "Open caregiver settings") {
                        app.caregiverUnlocked = true
                        open()
                    }
            } else {
                Button(action: open) { label }
                    .buttonStyle(TileButtonStyle())
                    .accessibilityLabel("Caregiver settings")
            }
        }
    }

    private func open() {
        if let action { action() } else { app.go(.caregiver) }
    }
}

/// Caregiver configuration for the active Haven.
struct CaregiverView: View {
    @Environment(AppModel.self) private var app
    var onClose: (() -> Void)? = nil
    @State private var newPhrase = ""
    @State private var newHavenName = ""

    var body: some View {
        @Bindable var app = app
        NavigationStack {
            Form {
                havenSection
                presetSection
                Section("Sound") {
                    Toggle("Quiet game effects", isOn: $app.haven.settings.quietEffects)
                    Toggle("Softer sound effects", isOn: $app.haven.settings.softerSounds)
                    Toggle("Gentle background music", isOn: $app.haven.settings.ambientMusic)
                    Picker("App sound ceiling", selection: $app.haven.settings.soundCeiling) {
                        Text("Soft").tag(0)
                        Text("Medium").tag(1)
                        Text("Full").tag(2)
                    }
                    .pickerStyle(.segmented)
                    Toggle("Speak My Voice cards aloud", isOn: $app.haven.settings.speech)
                }
                Section("Comfort") {
                    Toggle("Reduce motion", isOn: $app.haven.settings.reduceMotion)
                    Toggle("Gentle colors", isOn: $app.haven.settings.gentleColors)
                    Toggle("Larger communication cards", isOn: $app.haven.settings.largeCards)
                    Toggle("Larger activity tiles", isOn: $app.haven.settings.largeTiles)
                    Toggle("Haptics (on devices that support them)", isOn: $app.haven.settings.haptics)
                }
                Section("Endings and saving") {
                    Toggle("Gentle endings", isOn: $app.haven.settings.gentleEndings)
                    Picker("Ending countdown", selection: $app.haven.settings.endingSeconds) {
                        Text("None").tag(0)
                        Text("10 s").tag(10)
                        Text("20 s").tag(20)
                        Text("30 s").tag(30)
                        Text("60 s").tag(60)
                    }
                    Toggle("Allow saving artwork to Photos", isOn: $app.haven.settings.allowSaving)
                    Toggle("Caregiver gate (3-second hold)", isOn: $app.haven.settings.caregiverGate)
                }
                companionSection
                activitiesSection
                wordsSection
            }
            .navigationTitle("Caregiver · \(app.haven.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { close() }.font(.rounded(18, .bold))
                }
            }
        }
        .onChange(of: app.haven.settings) { _, _ in app.applyAudioSettings() }
    }

    private func close() {
        app.caregiverUnlocked = false
        if let onClose { onClose() } else { app.go(.home) }
    }

    // MARK: Havens

    @ViewBuilder private var havenSection: some View {
        @Bindable var app = app
        Section("This Haven") {
            TextField("Name", text: $app.haven.name)
                .font(.rounded(20, .bold))
            HStack(spacing: 14) {
                ForEach(0..<Palette.accents.count, id: \.self) { i in
                    Button {
                        app.haven.accent = i
                    } label: {
                        Circle().fill(Palette.accents[i])
                            .frame(width: 40, height: 40)
                            .overlay(Circle().strokeBorder(Palette.ink, lineWidth: app.haven.accent == i ? 3 : 0))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Palette.accentNames[i])
                }
            }
        }
        Section("All Havens (up to 6)") {
            ForEach(Array(app.havens.enumerated()), id: \.element.id) { i, h in
                HStack {
                    Circle().fill(Palette.accent(h.accent)).frame(width: 22, height: 22)
                    Text(h.name).font(.rounded(18, .semibold))
                    Spacer()
                    if i == app.activeIndex {
                        Text("Active").foregroundStyle(.secondary)
                    } else {
                        Button("Use") { app.switchHaven(i) }
                    }
                }
                .swipeActions {
                    if app.havens.count > 1 {
                        Button("Remove", role: .destructive) { app.removeHaven(at: i) }
                    }
                }
            }
            if app.havens.count < 6 {
                HStack {
                    TextField("New Haven name", text: $newHavenName)
                    Button("Add") {
                        app.addHaven(name: newHavenName.trimmingCharacters(in: .whitespaces))
                        newHavenName = ""
                    }
                }
            }
        }
    }

    private var presetSection: some View {
        Section("Quick presets") {
            HStack(spacing: 12) {
                presetButton("Quiet & Gentle", "quiet", [Color(hex: 0x9EDCFF), Color(hex: 0x7B6CFF)])
                presetButton("Colorful & Musical", "colorful", [Color(hex: 0xFF7AC6), Color(hex: 0xFFB000)])
                presetButton("Still & Simple", "still", [Color(hex: 0xA8E6CF), Color(hex: 0x3EA88F)])
            }
            .padding(.vertical, 4)
        }
    }

    private func presetButton(_ title: String, _ key: String, _ colors: [Color]) -> some View {
        Button(title) {
            app.applyPreset(key)
            SoundEngine.shared.ui(.sparkle, midi: 79)
        }
        .buttonStyle(JellyButtonStyle(colors: colors, radius: 18))
    }

    // MARK: Companion

    @ViewBuilder private var companionSection: some View {
        @Bindable var app = app
        Section("Companion") {
            HStack(spacing: 20) {
                CompanionView(settings: app.haven.companion, mood: .smile, size: 90)
                VStack(alignment: .leading) {
                    TextField("Name", text: $app.haven.companion.name).font(.rounded(20, .bold))
                    Picker("Color", selection: $app.haven.companion.colorIndex) {
                        ForEach(0..<CompanionSettings.colorNames.count, id: \.self) { i in
                            Text(CompanionSettings.colorNames[i]).tag(i)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            Picker("Accessory", selection: $app.haven.companion.accessory) {
                Text("Sprout").tag(CompanionAccessory.sprout)
                Text("Star").tag(CompanionAccessory.star)
                Text("Flower").tag(CompanionAccessory.flower)
            }
            .pickerStyle(.segmented)
            Picker("Presence", selection: $app.haven.companion.presence) {
                Text("Gentle").tag(CompanionPresence.gentle)
                Text("Still").tag(CompanionPresence.still)
                Text("Hidden").tag(CompanionPresence.hidden)
            }
            .pickerStyle(.segmented)
            Toggle("Larger companion", isOn: $app.haven.companion.large)
            Toggle("Show beside play", isOn: $app.haven.companion.showInPlay)
        }
    }

    // MARK: Activities

    @ViewBuilder private var activitiesSection: some View {
        Section("Activities (drag to reorder)") {
            ForEach(app.haven.orderedActivities) { a in
                HStack(spacing: 14) {
                    Image(systemName: a.symbol)
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(RoundedRectangle(cornerRadius: 10).fill(LinearGradient(colors: a.colors, startPoint: .top, endPoint: .bottom)))
                    Text(a.title).font(.rounded(18, .semibold))
                    Spacer()
                    Button {
                        app.toggleFavorite(a)
                    } label: {
                        Image(systemName: app.isFavorite(a) ? "star.fill" : "star")
                            .foregroundStyle(app.isFavorite(a) ? Palette.gold : .secondary)
                    }
                    .buttonStyle(.plain)
                    Toggle("Show", isOn: visibleBinding(a)).labelsHidden()
                }
            }
            .onMove { from, to in
                var order = app.haven.orderedActivities.map(\.rawValue)
                order.move(fromOffsets: from, toOffset: to)
                app.haven.order = order
            }
        }
        .environment(\.editMode, .constant(.active))
    }

    private func visibleBinding(_ a: ActivityID) -> Binding<Bool> {
        Binding(
            get: { !app.haven.hidden.contains(a.rawValue) },
            set: { show in
                if show {
                    app.haven.hidden.removeAll { $0 == a.rawValue }
                } else if app.haven.visibleActivities.count > 1 {
                    app.haven.hidden.append(a.rawValue)
                }
            }
        )
    }

    // MARK: Words

    @ViewBuilder private var wordsSection: some View {
        Section("My Voice words") {
            Text("Core words always stay. Add up to 16 of your own, and choose up to 4 cards to show during play.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            ForEach(Phrase.coreSet + app.haven.customPhrases) { p in
                HStack {
                    Image(systemName: p.symbol)
                        .foregroundStyle(Palette.rainbow[p.colorIndex % Palette.rainbow.count])
                        .frame(width: 30)
                    Text(p.text)
                    Spacer()
                    Button {
                        toggleQuick(p.id)
                    } label: {
                        Label(app.haven.quickCards.contains(p.id) ? "In play" : "Add to play",
                              systemImage: app.haven.quickCards.contains(p.id) ? "checkmark.circle.fill" : "plus.circle")
                    }
                    .buttonStyle(.borderless)
                    Button {
                        toggleFavoritePhrase(p.id)
                    } label: {
                        Image(systemName: app.haven.favoritePhrases.contains(p.id) ? "star.fill" : "star")
                            .foregroundStyle(Palette.gold)
                    }
                    .buttonStyle(.borderless)
                    if !p.core {
                        Button(role: .destructive) {
                            app.haven.customPhrases.removeAll { $0.id == p.id }
                            app.haven.quickCards.removeAll { $0 == p.id }
                        } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                    }
                }
            }
            if app.haven.customPhrases.count < 16 {
                HStack {
                    TextField("New words, e.g. I want my headphones", text: $newPhrase)
                    Button("Add") { addPhrase() }
                        .disabled(newPhrase.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func toggleQuick(_ id: String) {
        if let i = app.haven.quickCards.firstIndex(of: id) {
            app.haven.quickCards.remove(at: i)
        } else if app.haven.quickCards.count < 4 {
            app.haven.quickCards.append(id)
        }
    }

    private func toggleFavoritePhrase(_ id: String) {
        if let i = app.haven.favoritePhrases.firstIndex(of: id) {
            app.haven.favoritePhrases.remove(at: i)
        } else {
            app.haven.favoritePhrases.append(id)
        }
    }

    private func addPhrase() {
        let text = newPhrase.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        let symbols = ["heart.circle.fill", "headphones", "figure.wave", "fork.knife", "bed.double.fill",
                       "sun.max.fill", "hand.wave.fill", "music.note", "house.fill", "car.fill"]
        let n = app.haven.customPhrases.count
        let p = Phrase(id: "custom-\(UUID().uuidString)", text: text, symbol: symbols[n % symbols.count],
                       colorIndex: n % Palette.rainbow.count, core: false)
        app.haven.customPhrases.append(p)
        newPhrase = ""
    }
}
