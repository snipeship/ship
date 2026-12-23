import SwiftUI

enum LookCopy {
    static let title = "Look and feel"
}

/// Everything about how Ship looks and how its keys feel, in one place: the home screen's Settings and the stream's show
/// the same. Nothing waits for a Done: each touch is on the whole app at once, so the app is its own preview, and the
/// keyboard, which Settings may cover, has a small one here.
struct LookControls: View {
    static let iconsID = "lookIcons"

    @Bindable private var look = Look.shared
    @Environment(\.duoEnvironment) private var duo
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            themes
            accents
            glass
            if hasDeck { laptopScreen; keyboard }
            if AppIconPicker.offered { HomeGroup(title: "App icon") { AppIconPicker() }.id(Self.iconsID) }
            if look.changed {
                HomeGroup {
                    Button { withAnimation(.easeOut(duration: 0.2)) { look.reset() } } label: {
                        Text("Go back to the original look").font(.body).foregroundStyle(Palette.accent)
                            .frame(maxWidth: .infinity, alignment: .leading).modifier(HomeRow()).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: look.theme)
        .sensoryFeedback(.selection, trigger: look.accent)
        .sensoryFeedback(.selection, trigger: look.finish)
    }

    /// Only a phone that folds has the laptop's keyboard.
    private var hasDeck: Bool { duo.hinge != .unknown }

    // MARK: Themes

    private var themes: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Theme")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 150 : 98), spacing: 12, alignment: .top)], spacing: 14) {
                ForEach(SeaTheme.allCases) { ThemeCard(theme: $0, look: look) }
            }
            Text(look.theme.line)
                .font(.footnote)
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
            if look.theme == .own {
                HomeGroup {
                    ColorPicker(selection: Binding(get: { Color(hex: look.own) }, set: { look.own = $0.hexValue }), supportsOpacity: false) { Text("Water").font(.body) }
                        .modifier(HomeRow())
                }
            }
            if look.theme == .openSea {
                HomeGroup {
                    HStack {
                        Text("Time of day").font(.body)
                        Spacer(minLength: 8)
                        Picker("Time of day", selection: $look.time) {
                            Text("Automatic").tag(SeaTime?.none)
                            ForEach(SeaTime.allCases, id: \.self) { Text($0.title).tag(SeaTime?.some($0)) }
                        }
                        .labelsHidden()
                        .tint(Palette.muted)
                    }
                    .modifier(HomeRow())
                }
            }
        }
    }

    // MARK: Accent

    private var accents: some View {
        let themes = look.theme.tones(own: look.own).accent
        return HomeGroup(title: "Accent", foot: "Links, the window that’s showing, and keys that are on.") {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    swatch("The theme’s own", themes, on: look.accent == nil, symbol: "water.waves") { look.accent = nil }
                    ForEach(AccentChoice.swatches.filter { $0.hex != themes }, id: \.hex) { s in
                        swatch(s.name, s.hex, on: look.accent == s.hex) { look.accent = s.hex }
                    }
                    ColorPicker("Another color", selection: Binding(get: { Color(hex: look.accent ?? themes) }, set: { look.accent = $0.hexValue }), supportsOpacity: false)
                        .labelsHidden()
                        .frame(width: 44, height: 44)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
    }

    private func swatch(_ name: String, _ hex: UInt32, on: Bool, symbol: String? = nil, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            Circle().fill(Color(hex: hex))
                .frame(width: 32, height: 32)
                .overlay {
                    if let name = on ? "checkmark" : symbol {
                        Image(systemName: name).font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.launch)
                    }
                }
                .padding(4)
                .overlay { Circle().strokeBorder(Palette.text, lineWidth: 2).opacity(on ? 1 : 0) }
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Glass

    private var glass: some View {
        HomeGroup(title: "Glass") {
            choice("Style", selection: $look.glass, GlassChoice.allCases.map { ($0, $0.title) })
            HomeDivider()
            Toggle(isOn: $look.windowColour) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Color from your windows").font(.body)
                    Text("The controls glow with what’s on your Mac").font(.footnote).foregroundStyle(Palette.muted)
                }
            }
            .tint(Palette.on)
            .modifier(HomeRow())
        }
    }

    // MARK: The laptop's screen

    private var laptopScreen: some View {
        HomeGroup(title: "Laptop screen") {
            Toggle(isOn: $look.fillScreen) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Fill the screen").font(.body)
                    Text("Off leaves a black margin, clear of the rounded corners").font(.footnote).foregroundStyle(Palette.muted)
                }
            }
            .tint(Palette.on)
            .modifier(HomeRow())
        }
    }

    // MARK: Keyboard

    private var keyboard: some View {
        HomeGroup(title: "Laptop keyboard") {
            KeyboardPreview(dress: LaptopDeckDress(tones: look.deck, backlight: look.backlight, accent: look.tones.accent))
                .frame(maxWidth: .infinity)
            HomeDivider()
            choice("Finish", selection: $look.finish, KeyFinish.allCases.map { ($0, $0.title) }, menu: true)
            HomeDivider()
            choice("Backlight", selection: $look.backlight, Backlight.allCases.map { ($0, $0.title) })
            HomeDivider()
            choice("Key feel", selection: $look.feel, KeyFeel.allCases.map { ($0, $0.title) })
            HomeDivider()
            Toggle(isOn: $look.clicks) { Text("Key sounds").font(.body) }.tint(Palette.on).modifier(HomeRow())
        }
    }

    // MARK: Pieces

    private func title(_ words: String) -> some View {
        Text(words).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.muted).padding(.horizontal, 16).accessibilityAddTraits(.isHeader)
    }

    /// A row with its few choices beside its name; under it when the words are large.
    @ViewBuilder private func choice<V: Hashable>(_ name: String, selection: Binding<V>, _ all: [(V, String)], menu: Bool = false) -> some View {
        let picker = Picker(name, selection: selection) { ForEach(all, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden()
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text(name).font(.body).lineLimit(1).fixedSize()
                Spacer(minLength: 8)
                if menu { picker.pickerStyle(.menu).tint(Palette.muted) } else { picker.pickerStyle(.segmented).frame(width: 216) }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(name).font(.body)
                if menu { picker.pickerStyle(.menu).tint(Palette.muted) } else { picker.pickerStyle(.segmented) }
            }
        }
        .modifier(HomeRow())
    }
}

/// A theme as its own small view of the sea.
private struct ThemeCard: View {
    let theme: SeaTheme
    let look: Look
    private var on: Bool { look.theme == theme }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        Button { withAnimation(.easeOut(duration: 0.25)) { look.theme = theme } } label: {
            VStack(spacing: 7) {
                SeaScene(scenery: theme.scenery(own: look.own, time: look.time ?? Look.clock), horizon: 0.62, sun: 0.64)
                    .frame(height: 84)
                    .overlay(alignment: .topLeading) {
                        if theme == .own { Image(systemName: "paintpalette.fill").font(.system(size: 14)).foregroundStyle(.white).padding(9) }
                    }
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(.white.opacity(0.14), lineWidth: 1) }
                    .padding(4)
                    .overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Palette.accent, lineWidth: 2.5).opacity(on ? 1 : 0) }
                Text(theme.title)
                    .font(.footnote.weight(on ? .semibold : .regular))
                    .foregroundStyle(on ? Palette.text : Palette.barLabel)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Six of the real caps on the real metal: a modifier that is on, four letters and return.
private struct KeyboardPreview: View {
    let dress: LaptopDeckDress
    @Environment(\.displayScale) private var scale

    private static let keys: [(key: DeckKey, width: CGFloat)] = [
        (DeckKey(id: "command", usage: 0, role: .command, legend: .modifier("command", symbol: "command", trailing: true), name: ""), 58),
    ] + "SHIP".map { (DeckKey(id: String($0), usage: 0, role: .key, legend: .letter(String($0)), name: ""), 42) } + [
        (DeckKey(id: "return", usage: 0, role: .key, legend: .word("return", trailing: true), name: ""), 58),
    ]

    var body: some View {
        let height: CGFloat = 40, gap: CGFloat = 5
        let whole = Self.keys.reduce(0) { $0 + $1.width } + gap * CGFloat(Self.keys.count - 1)
        HStack(spacing: gap - 2 * DeckPaint.bleed) {
            ForEach(Array(Self.keys.enumerated()), id: \.offset) { i, item in
                var state = DeckPaint.CapState()
                let _ = { state.lit = i == 0 }()
                let x = Self.keys.prefix(i).reduce(0) { $0 + $1.width + gap } + item.width / 2
                Image(uiImage: DeckPaint.cap(item.key, size: CGSize(width: item.width, height: height), state: state, light: 0.6, modifierWords: 9.5, scale: scale,
                                             tones: dress.tones, glow: dress.glow(across: x / whole)))
            }
        }
        .padding(7 - DeckPaint.bleed)
        .background(DeckInset(radius: 13, fill: Color(hex: dress.tones.well)))
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity)
        .background {
            LinearGradient(colors: [Color(hex: dress.tones.plateTop), Color(hex: dress.tones.plateLow)], startPoint: .top, endPoint: .bottom)
                .overlay { Image(uiImage: DeckPaint.grain).resizable(resizingMode: .tile) }
        }
        .accessibilityHidden(true)
    }
}
