import SwiftUI
import UIKit

// MARK: - Theme Groups & Models

enum ThemeGroup: String, CaseIterable, Identifiable {
    case all = "All"
    case rainbow = "Color Changing"
    case minimal = "Minimal"
    case skeuomorphic = "Skeuomorphic"

    var id: String { rawValue }
}

struct ThemePreviewItem: Identifiable {
    let id: String
    let name: String
    let subtitle: String
    let group: ThemeGroup
    let sampleTheme: AppTheme
    let isRainbow: Bool

    init(theme: AppTheme, subtitle: String, group: ThemeGroup, isRainbow: Bool = false) {
        self.id = theme.id
        self.name = theme.name
        self.subtitle = subtitle
        self.group = group
        self.sampleTheme = theme
        self.isRainbow = isRainbow
    }

    /// Pre-configured theme preview items
    static let allItems: [ThemePreviewItem] = [
        // Skeuomorphic themes
        ThemePreviewItem(theme: .skeuoLight, subtitle: "Light Skeuomorphic · Soft Shadows", group: .skeuomorphic),
        ThemePreviewItem(theme: .skeuoGray, subtitle: "Gray · Soft Tactile Shadows", group: .skeuomorphic),
        ThemePreviewItem(theme: .skeuoDarkGray, subtitle: "Dark Gray · Deep Tactile Highlights", group: .skeuomorphic),
        ThemePreviewItem(theme: .skeuoDark, subtitle: "Dark Skeuomorphic · Subtle Highlights", group: .skeuomorphic),
        ThemePreviewItem(theme: .skeuomorphicBlue, subtitle: "Classic Blue · 3D Tactile", group: .skeuomorphic),
        ThemePreviewItem(theme: .skeuomorphicBlueLight, subtitle: "Sky Blue · Layered Highlights", group: .skeuomorphic),
        ThemePreviewItem(theme: .skeuomorphicBlueDark, subtitle: "Midnight Navy · Embossed Tactile", group: .skeuomorphic),

        // Minimal
        ThemePreviewItem(theme: .midnight, subtitle: "Classic Navy · Elegant & Immersive", group: .minimal),
        ThemePreviewItem(theme: .oledBlack, subtitle: "Pure Black · Minimalist Lines", group: .minimal),

        // Auto-cycling theme
        ThemePreviewItem(
            theme: AppTheme.rainbow(at: Date()),
            subtitle: "Flowing Spectrum · Auto Cycling",
            group: .rainbow,
            isRainbow: true
        ),
        ThemePreviewItem(
            theme: AppTheme.oledColorThemes.first { $0.id == "oled-pink" } ?? .oledBlack,
            subtitle: "Soft Pink · Gentle Night Glow",
            group: .minimal
        ),
        ThemePreviewItem(
            theme: AppTheme.oledColorThemes.first { $0.id == "oled-red" } ?? .oledBlack,
            subtitle: "Deep Red · Darkroom Comfort",
            group: .minimal
        ),
        ThemePreviewItem(
            theme: AppTheme.oledColorThemes.first { $0.id == "oled-orange" } ?? .oledBlack,
            subtitle: "Digital Neon Orange · Vibrant & Crisp",
            group: .minimal
        ),
        ThemePreviewItem(
            theme: AppTheme.oledColorThemes.first { $0.id == "oled-yellow" } ?? .oledBlack,
            subtitle: "Vivid Yellow · High Contrast",
            group: .minimal
        ),
        ThemePreviewItem(
            theme: AppTheme.oledColorThemes.first { $0.id == "oled-green" } ?? .oledBlack,
            subtitle: "Classic Phosphor · Radar Terminal",
            group: .minimal
        ),
        ThemePreviewItem(
            theme: AppTheme.oledColorThemes.first { $0.id == "oled-cyan" } ?? .oledBlack,
            subtitle: "Tech Cyan · Cool & Crisp",
            group: .minimal
        ),
        ThemePreviewItem(
            theme: AppTheme.oledColorThemes.first { $0.id == "oled-blue" } ?? .oledBlack,
            subtitle: "Deep Space Blue · Calm & Serene",
            group: .minimal
        ),
        ThemePreviewItem(
            theme: AppTheme.oledColorThemes.first { $0.id == "oled-purple" } ?? .oledBlack,
            subtitle: "Neon Violet · Modern Dark Hue",
            group: .minimal
        )
    ]
}

// MARK: - Theme Selection Sheet View

struct ThemeSelectionSheet: View {
    @Binding var selectedThemeID: String
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appLanguage") private var appLanguage: String = "system"

    @State private var selectedGroup: ThemeGroup = .all
    @State private var showNamingGuide = false

    private var displayedGroups: [ThemeGroup] {
        selectedGroup == .all ? [.rainbow, .minimal, .skeuomorphic] : [selectedGroup]
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Category filter pill bar
                categoryFilterBar
                    .padding(.vertical, 12)
                    .background(Color(UIColor.secondarySystemBackground))
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 24)
                            .onEnded { value in
                                if value.translation.height > 70,
                                   abs(value.translation.width) < 80 {
                                    dismiss()
                                }
                            }
                    )

                // Card grid display
                GeometryReader { geometry in
                    let columnCount = geometry.size.width < 600 ? 2 : 4
                    let gridColumns = Array(
                        repeating: GridItem(.flexible(), spacing: 20),
                        count: columnCount
                    )

                    ScrollView {
                        VStack(alignment: .leading, spacing: 28) {
                            ForEach(displayedGroups) { group in
                                VStack(alignment: .leading, spacing: 14) {
                                    Text(LocalizedStringKey(group.rawValue))
                                        .font(.title3.weight(.bold))
                                        .padding(.horizontal, 16)

                                    LazyVGrid(columns: gridColumns, spacing: 20) {
                                        ForEach(ThemePreviewItem.allItems.filter { $0.group == group }) { item in
                                            ThemeCardView(
                                                item: item,
                                                isSelected: AppTheme.resolve(id: selectedThemeID, at: .now).id == item.id
                                            ) {
                                                selectTheme(item)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                }
                            }
                        }
                        .padding(.top, 16)

//                        // Bottom screenshot guide banner
//                        screenshotTipBanner
//                            .padding(.horizontal, 16)
//                            .padding(.bottom, 24)
                    }
                }
            }
            .background(Color(UIColor.systemGroupedBackground))
            .navigationTitle("Theme Selection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
//                ToolbarItem(placement: .cancellationAction) {
//                    HStack(spacing: 12) {
//                        Button {
//                            showNamingGuide = true
//                        } label: {
//                            Image(systemName: "info.circle")
//                        }
//
//                        Menu {
//                            Picker("Language", selection: $appLanguage) {
//                                ForEach(AppLanguage.allCases) { lang in
//                                    Text(lang.displayName).tag(lang.rawValue)
//                                }
//                            }
//                        } label: {
//                            Image(systemName: "globe")
//                        }
//                    }
//                }
                SettingsDoneToolbarItem(theme: AppTheme.resolve(id: selectedThemeID, at: .now).settingsTheme) { dismiss() }
            }
            .sheet(isPresented: $showNamingGuide) {
                ThemeNamingGuideView()
                    .settingsAppearance()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func selectTheme(_ item: ThemePreviewItem) {
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
            selectedThemeID = item.id
        }
        dismiss()
    }

    // Category toggle pills
    private var categoryFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ThemeGroup.allCases) { group in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            selectedGroup = group
                        }
                    } label: {
                        Text(LocalizedStringKey(group.rawValue))
                            .font(.subheadline)
                            .fontWeight(selectedGroup == group ? .semibold : .regular)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                Capsule()
                                    .fill(selectedGroup == group ? Color.accentColor : Color(UIColor.tertiarySystemFill))
                            )
                            .foregroundStyle(selectedGroup == group ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

//    // Bottom tip banner
//    private var screenshotTipBanner: some View {
//        Button {
//            showNamingGuide = true
//        } label: {
//            HStack(spacing: 12) {
//                Image(systemName: "photo.on.rectangle.angled")
//                    .font(.title3)
//                    .foregroundStyle(Color.accentColor)
//
//                VStack(alignment: .leading, spacing: 2) {
//                    Text("Custom Theme Screenshots Ready")
//                        .font(.footnote)
//                        .fontWeight(.semibold)
//                        .foregroundStyle(Color.primary)
//                    Text("Add matching image sets into Assets to display screenshots. Tap to view naming list.")
//                        .font(.caption2)
//                        .foregroundStyle(Color.secondary)
//                }
//
//                Spacer()
//
//                Image(systemName: "chevron.right")
//                    .font(.caption)
//                    .foregroundStyle(Color.secondary)
//            }
//            .padding(12)
//            .background(
//                RoundedRectangle(cornerRadius: 12, style: .continuous)
//                    .fill(Color(UIColor.secondarySystemGroupedBackground))
//            )
//            .overlay(
//                RoundedRectangle(cornerRadius: 12, style: .continuous)
//                    .stroke(Color(UIColor.separator).opacity(0.3), lineWidth: 1)
//            )
//        }
//        .buttonStyle(.plain)
//    }
}

// MARK: - Theme Card View

struct ThemeCardView: View {
    let item: ThemePreviewItem
    let isSelected: Bool
    let onSelect: () -> Void

    private var theme: AppTheme { item.sampleTheme }

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 10) {
                // 1. Screenshot/preview area (4:3 aspect ratio)
                ZStack(alignment: .topTrailing) {
                    previewContent
                        .frame(maxWidth: .infinity)
                        .aspectRatio(4 / 3, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    // Selected status indicator
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Color.white, Color.accentColor)
                            .background(Circle().fill(Color.white).padding(2))
                            .padding(8)
                            .transition(.scale.combined(with: .opacity))
                    }
                }

                // 3. Color dots preview (Background, Card, Accent)
                HStack(spacing: 5) {
                    colorDot(theme.background, border: theme.stroke ?? Color.gray.opacity(0.3))
                    colorDot(theme.card, border: theme.stroke ?? Color.gray.opacity(0.3))
                    if item.isRainbow {
                        Circle()
                            .fill(
                                AngularGradient(
                                    gradient: Gradient(colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .red]),
                                    center: .center
                                )
                            )
                            .frame(width: 12, height: 12)
                    } else {
                        colorDot(theme.accent)
                    }
                    Spacer()
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(UIColor.secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(
                        isSelected ? Color.accentColor : Color(UIColor.separator).opacity(0.4),
                        lineWidth: isSelected ? 2.5 : 1
                    )
            )
            .shadow(
                color: isSelected ? Color.accentColor.opacity(0.2) : Color.black.opacity(0.04),
                radius: isSelected ? 8 : 4,
                x: 0,
                y: isSelected ? 4 : 2
            )
        }
        .buttonStyle(ThemeCardScaleButtonStyle())
        .accessibilityLabel(Text(LocalizedStringKey(item.name)))
    }

    // Preview core: prioritizes user screenshots in Assets, falls back to dashboard mockup card
    @ViewBuilder
    private var previewContent: some View {
        if let screenshot = loadScreenshotImage(for: item.id) {
            Image(uiImage: screenshot)
                .resizable()
                .scaledToFill()
        } else {
            // Aesthetic mockup preview when screenshot is not added
            mockupPreview
        }
    }

    /// Attempts to load theme screenshot
    /// Searches in order:
    /// 1. "theme_preview_<id>" (e.g. theme_preview_skeuomorphic-light, theme_preview_skeuomorphic_light)
    /// 2. "preview_<id>"
    /// 3. "theme_<id>"
    /// 4. "<id>"
    private func loadScreenshotImage(for id: String) -> UIImage? {
        let normalizedID = id.replacingOccurrences(of: "-", with: "_")
        let aliases: [String]
        switch id {
        case "skeuomorphic-gray": aliases = ["theme_preview_gray", "preview_gray"]
        case "skeuomorphic-dark-gray": aliases = ["theme_preview_dark-gray", "theme_preview_dark_gray", "preview_dark-gray", "preview_dark_gray"]
        default: aliases = []
        }
        let candidates = aliases + [
            "theme_preview_\(id)",
            "theme_preview_\(normalizedID)",
            "preview_\(id)",
            "preview_\(normalizedID)",
            "theme_\(id)",
            "theme_\(normalizedID)",
            id,
            normalizedID
        ]
        for name in candidates {
            if let image = UIImage(named: name) {
                return image
            }
        }
        return nil
    }

    /// Miniature dashboard mockup preview
    private var mockupPreview: some View {
        ZStack {
            // Background layer
            if item.isRainbow {
                LinearGradient(
                    colors: [Color(hex: 0x1A0933), Color(hex: 0x051E3C), Color(hex: 0x0A2B1D)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            } else if let bgGrad = theme.backgroundGradient {
                bgGrad
            } else {
                theme.background
            }

            // Internal mock widgets
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    // Mock clock widget
                    VStack(alignment: .leading, spacing: 2) {
                        Text("09:41")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(item.isRainbow ? Color(hex: 0xFFD84D) : theme.primary)
                            .monospacedDigit()
                        Text("MON, NOV 1")
                            .font(.system(size: 7, weight: .medium))
                            .foregroundStyle(theme.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(theme.card)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(theme.stroke ?? Color.clear, lineWidth: 0.5)
                    )

                    Spacer(minLength: 0)

                    // Mock weather widget
                    HStack(spacing: 4) {
                        Image(systemName: "sun.max.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(item.isRainbow ? Color.orange : theme.accent)
                        Text("24°")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(theme.primary)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(theme.card)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(theme.stroke ?? Color.clear, lineWidth: 0.5)
                    )
                }

                Spacer(minLength: 0)

                // Subtle bottom tip: screenshot support
                HStack(spacing: 3) {
                    Image(systemName: "camera")
                        .font(.system(size: 8))
                    Text("Supports screenshot")
                        .font(.system(size: 8))
                }
                .foregroundStyle(theme.dim)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.black.opacity(0.25)))
            }
            .padding(8)
        }
    }

    private func colorDot(_ color: Color, border: Color? = nil) -> some View {
        Circle()
            .fill(color)
            .frame(width: 12, height: 12)
            .overlay(
                Circle()
                    .stroke(border ?? Color.clear, lineWidth: 0.5)
            )
    }
}

// Card touch micro-spring scale button style
struct ThemeCardScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - Screenshot Naming Guide Modal

struct ThemeNamingGuideView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Capture screenshots for each theme, then create **Image Sets** in **Assets.xcassets** using the names listed below. The cards will automatically display your screenshots.")
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                } header: {
                    Text("Usage Guide")
                }

                Section {
                    ForEach(ThemePreviewItem.allItems) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(LocalizedStringKey(item.name))
                                    .font(.system(size: 14, weight: .medium))
                                Text(LocalizedStringKey(item.subtitle))
                                    .font(.caption2)
                                    .foregroundStyle(Color.secondary)
                            }
                            Spacer()
                            Text("theme_preview_\(item.id)")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color.accentColor.opacity(0.1))
                                )
                        }
                    }
                } header: {
                    Text("Image Set Naming List")
                }
            }
            .navigationTitle("Screenshot Asset Names")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }
}
