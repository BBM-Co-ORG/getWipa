import SwiftUI
import AppKit

// MARK: - NSColor Hex & Adaptive Helper

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    static func wipaAdaptive(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1.0, darkAlpha: CGFloat = 1.0) -> NSColor {
        NSColor(name: nil) { appearance in
            if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
                return NSColor(hex: dark, alpha: darkAlpha)
            }
            return NSColor(hex: light, alpha: lightAlpha)
        }
    }
}

// MARK: - Quiet Luminance & Liquid Glass Design Tokens

enum WipaTheme {
    // Base Surfaces (Adaptive Light: Crystal Frost / Dark: Obsidian Glass)
    static let canvas = Color(nsColor: .wipaAdaptive(light: 0xF4F7FC, dark: 0x0D1220, lightAlpha: 0.62, darkAlpha: 0.56))
    static let sidebarTint = Color(nsColor: .wipaAdaptive(light: 0xF8FAFF, dark: 0x0A0E1A, lightAlpha: 0.52, darkAlpha: 0.44))
    static let surface = Color(nsColor: .wipaAdaptive(light: 0xFFFFFF, dark: 0x161C2C, lightAlpha: 0.80, darkAlpha: 0.72))
    static let elevated = Color(nsColor: .wipaAdaptive(light: 0xFFFFFF, dark: 0x1D2438, lightAlpha: 0.88, darkAlpha: 0.78))
    static let subtle = Color(nsColor: .wipaAdaptive(light: 0x0F172A, dark: 0xFFFFFF, lightAlpha: 0.048, darkAlpha: 0.06))

    // Specular & Hairline Glass Borders
    static let borderHairline = Color(nsColor: .wipaAdaptive(light: 0x0F172A, dark: 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.12))
    static let borderGlassTop = Color(nsColor: .wipaAdaptive(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.90, darkAlpha: 0.24))
    static let borderSpecular = Color(nsColor: .wipaAdaptive(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.88, darkAlpha: 0.16))

    // Anti-Fatigue Typography Inks
    static let textPrimary = Color(nsColor: .wipaAdaptive(light: 0x141925, dark: 0xEDF1F9))
    static let textSecondary = Color(nsColor: .wipaAdaptive(light: 0x4E596E, dark: 0x9CA7BC))
    static let textTertiary = Color(nsColor: .wipaAdaptive(light: 0x7A869C, dark: 0x6D7890))

    // Signature Prism Luminance
    static let prismCyan = Color(nsColor: NSColor(hex: 0x06B6D4))
    static let prismCobalt = Color(nsColor: NSColor(hex: 0x2563EB))
    static let prismViolet = Color(nsColor: NSColor(hex: 0x7C3AED))

    static let prismGradient = LinearGradient(
        colors: [prismCyan, prismCobalt, prismViolet],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let prismBorderGradient = LinearGradient(
        colors: [
            Color.white.opacity(0.42),
            prismCyan.opacity(0.45),
            prismCobalt.opacity(0.32),
            prismViolet.opacity(0.45)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    // Workflow Semantic Accents (WCAG AA compliant)
    static let dictationInk = Color(nsColor: .wipaAdaptive(light: 0x0284C7, dark: 0x38BDF8))
    static let dictationSoft = Color(nsColor: .wipaAdaptive(light: 0x0284C7, dark: 0x38BDF8, lightAlpha: 0.12, darkAlpha: 0.16))

    static let meetingsInk = Color(nsColor: .wipaAdaptive(light: 0xDB2777, dark: 0xF472B6))
    static let meetingsSoft = Color(nsColor: .wipaAdaptive(light: 0xDB2777, dark: 0xF472B6, lightAlpha: 0.11, darkAlpha: 0.16))

    static let agentInk = Color(nsColor: .wipaAdaptive(light: 0xB45309, dark: 0xFBBF24))
    static let agentIcon = Color(nsColor: .wipaAdaptive(light: 0xD97706, dark: 0xFBBF24))
    static let agentSoft = Color(nsColor: .wipaAdaptive(light: 0xD97706, dark: 0xFBBF24, lightAlpha: 0.12, darkAlpha: 0.16))

    static let aiInk = Color(nsColor: .wipaAdaptive(light: 0x6D28D9, dark: 0xA78BFA))
    static let aiSoft = Color(nsColor: .wipaAdaptive(light: 0x6D28D9, dark: 0xA78BFA, lightAlpha: 0.11, darkAlpha: 0.16))

    static let statusReady = Color(nsColor: .wipaAdaptive(light: 0x059669, dark: 0x34D399))
    static let statusReadySoft = Color(nsColor: .wipaAdaptive(light: 0x059669, dark: 0x34D399, lightAlpha: 0.12, darkAlpha: 0.16))

    static let statusRecording = Color(nsColor: .wipaAdaptive(light: 0xE11D48, dark: 0xFB7185))
    static let statusRecordingSoft = Color(nsColor: .wipaAdaptive(light: 0xE11D48, dark: 0xFB7185, lightAlpha: 0.12, darkAlpha: 0.18))

    static let hudBackground = Color(nsColor: NSColor(hex: 0x0D1220, alpha: 0.74))

    static let cardRadius: CGFloat = 16
    static let innerRadius: CGFloat = 10
    static let thaiLineSpacing: CGFloat = 6.5

    // Dynamic Glass Preset Opacity Helpers
    static func windowCanvasTint(for finish: GlassFinish) -> Color {
        switch finish {
        case .quiet:
            return Color(nsColor: .wipaAdaptive(light: 0xF5F7FC, dark: 0x0E1320, lightAlpha: 0.84, darkAlpha: 0.82))
        case .liquid:
            return Color(nsColor: .wipaAdaptive(light: 0xF2F6FC, dark: 0x0D1220, lightAlpha: 0.62, darkAlpha: 0.58))
        case .prism:
            return Color(nsColor: .wipaAdaptive(light: 0xEFF5FF, dark: 0x0B1020, lightAlpha: 0.44, darkAlpha: 0.42))
        }
    }

    static func cardSurfaceTint(for finish: GlassFinish, isHero: Bool) -> Color {
        let boost: CGFloat = isHero ? -0.06 : 0.10
        switch finish {
        case .quiet:
            return Color(nsColor: .wipaAdaptive(light: 0xFFFFFF, dark: 0x171D2C, lightAlpha: min(0.95, 0.88 + boost), darkAlpha: min(0.92, 0.82 + boost)))
        case .liquid:
            return Color(nsColor: .wipaAdaptive(light: 0xFFFFFF, dark: 0x161D2F, lightAlpha: min(0.92, 0.74 + boost), darkAlpha: min(0.86, 0.66 + boost)))
        case .prism:
            return Color(nsColor: .wipaAdaptive(light: 0xFFFFFF, dark: 0x141B2E, lightAlpha: min(0.84, 0.60 + boost), darkAlpha: min(0.76, 0.52 + boost)))
        }
    }

    static func sheenOpacity(for finish: GlassFinish) -> Double {
        switch finish {
        case .quiet: return 0.10
        case .liquid: return 0.20
        case .prism: return 0.30
        }
    }
}

// MARK: - Brand Assets & Monochrome Menu Bar Template Icon

enum WipaBrandAssets {
    static let logoImage: NSImage? = {
        if let url = Bundle.module.url(forResource: "WipaLogo", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        if let url = Bundle.main.url(forResource: "WipaLogo", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return nil
    }()

    /// Crisp 20x18pt macOS Monochrome Template Icon ("Wi" + 4-point star)
    static let menuBarIcon: NSImage = {
        let size = NSSize(width: 20, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.labelColor.setStroke()
            NSColor.labelColor.setFill()

            let wPath = NSBezierPath()
            wPath.lineWidth = 2.0
            wPath.lineCapStyle = .round
            wPath.lineJoinStyle = .round
            wPath.move(to: NSPoint(x: 2.2, y: 12.6))
            wPath.line(to: NSPoint(x: 4.8, y: 4.2))
            wPath.line(to: NSPoint(x: 7.9, y: 10.8))
            wPath.line(to: NSPoint(x: 11.0, y: 4.2))
            wPath.line(to: NSPoint(x: 13.4, y: 10.6))
            wPath.stroke()

            let iPath = NSBezierPath()
            iPath.lineWidth = 2.0
            iPath.lineCapStyle = .round
            iPath.move(to: NSPoint(x: 16.4, y: 9.2))
            iPath.line(to: NSPoint(x: 16.4, y: 4.2))
            iPath.stroke()

            let cx: CGFloat = 16.4
            let cy: CGFloat = 13.6
            let outer: CGFloat = 2.6
            let inner: CGFloat = 0.85
            let star = NSBezierPath()
            star.move(to: NSPoint(x: cx, y: cy + outer))
            star.line(to: NSPoint(x: cx + inner, y: cy + inner))
            star.line(to: NSPoint(x: cx + outer, y: cy))
            star.line(to: NSPoint(x: cx + inner, y: cy - inner))
            star.line(to: NSPoint(x: cx, y: cy - outer))
            star.line(to: NSPoint(x: cx - inner, y: cy - inner))
            star.line(to: NSPoint(x: cx - outer, y: cy))
            star.line(to: NSPoint(x: cx - inner, y: cy + inner))
            star.close()
            star.fill()

            return true
        }
        image.isTemplate = true
        return image
    }()
}

// MARK: - macOS Liquid Glass Window Configurator

// MARK: - Window Mode & Compact Environment

private struct WipaIsCompactWindowKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

private struct WipaIsNarrowContentKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var wipaIsCompactWindow: Bool {
        get { self[WipaIsCompactWindowKey.self] }
        set { self[WipaIsCompactWindowKey.self] = newValue }
    }

    /// True whenever the active content pane is narrower than 640pt
    /// (both in Compact Mode and when an expanded window with sidebar is resized to 640–850pt).
    var wipaIsNarrowContent: Bool {
        get { self[WipaIsNarrowContentKey.self] }
        set { self[WipaIsNarrowContentKey.self] = newValue }
    }
}

@MainActor
final class WipaWindowModeController: ObservableObject {
    static let shared = WipaWindowModeController()

    static let compactThreshold: CGFloat = 640
    static let companionSize = CGSize(width: 396, height: 540)
    static let defaultFullSize = CGSize(width: 1040, height: 680)

    weak var mainWindow: NSWindow?
    var openMainWindowHandler: (() -> Void)?
    @Published var isCompact: Bool = false
    private var lastFullSize: CGSize = defaultFullSize

    private init() {}

    func register(window: NSWindow) {
        guard !(window is NSPanel), window.styleMask.contains(.titled) else { return }
        if mainWindow !== window {
            mainWindow = window
        }
        window.isReleasedWhenClosed = false
        syncCompactState(width: window.frame.width)
    }

    private func resolveMainWindow() -> NSWindow? {
        if let mainWindow {
            return mainWindow
        }
        let candidate = NSApp.windows.first { win in
            !(win is NSPanel)
                && win.styleMask.contains(.titled)
                && (win.identifier?.rawValue == "main" || win.title.contains("Wipa"))
        } ?? NSApp.windows.first { win in
            !(win is NSPanel) && win.styleMask.contains(.titled)
        }
        if let candidate {
            mainWindow = candidate
        }
        return candidate
    }

    func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = resolveMainWindow() {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
                var frame = window.frame
                if frame.width < 360 || frame.height < 420 {
                    frame.size = Self.defaultFullSize
                }
                if !visible.intersects(frame) {
                    frame.origin = CGPoint(
                        x: visible.midX - frame.width / 2,
                        y: visible.midY - frame.height / 2
                    )
                }
                window.setFrame(frame, display: true)
            }
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            syncCompactState(width: window.frame.width)
            return
        }
        openMainWindowHandler?()
    }

    func syncCompactState(width: CGFloat) {
        let compact = width < Self.compactThreshold
        if isCompact != compact {
            isCompact = compact
        }
        if !compact && width >= 720, let frame = mainWindow?.frame {
            lastFullSize = frame.size
        }
    }

    func toggleCompactMode() {
        setCompactMode(!isCompact)
    }

    func setCompactMode(_ compact: Bool) {
        guard let window = resolveMainWindow() else {
            isCompact = compact
            return
        }
        mainWindow = window
        let current = window.frame
        if !isCompact && current.width >= 720 {
            lastFullSize = current.size
        }

        let targetSize: CGSize = compact
            ? Self.companionSize
            : CGSize(
                width: max(lastFullSize.width, Self.defaultFullSize.width),
                height: max(lastFullSize.height, Self.defaultFullSize.height)
            )
        // Anchor top-right when shrinking/expanding so the companion stays docked nicely at the side of the workspace
        var newOrigin = CGPoint(
            x: current.maxX - targetSize.width,
            y: current.maxY - targetSize.height
        )
        if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
            newOrigin.x = max(visible.minX + 8, min(newOrigin.x, visible.maxX - targetSize.width - 8))
            newOrigin.y = max(visible.minY + 8, min(newOrigin.y, visible.maxY - targetSize.height - 8))
        }

        let targetFrame = NSRect(origin: newOrigin, size: targetSize)
        window.setFrame(targetFrame, display: true, animate: true)
        window.makeKeyAndOrderFront(nil)
        isCompact = compact
    }
}

struct LiquidGlassWindowAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.isOpaque = false
            window.backgroundColor = .clear
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.isMovableByWindowBackground = true
            WipaWindowModeController.shared.register(window: window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window {
                WipaWindowModeController.shared.register(window: window)
            }
        }
    }
}

struct LiquidGlassStageBackdrop: View {
    let finish: GlassFinish

    var body: some View {
        ZStack {
            VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
            WipaTheme.windowCanvasTint(for: finish)

            // Subtle ambient prismatic luminance glow in top-left & bottom-right corners
            RadialGradient(
                colors: [WipaTheme.prismCyan.opacity(finish == .prism ? 0.16 : 0.09), .clear],
                center: .topLeading,
                startRadius: 20,
                endRadius: 420
            )
            RadialGradient(
                colors: [WipaTheme.prismViolet.opacity(finish == .prism ? 0.16 : 0.09), .clear],
                center: .bottomTrailing,
                startRadius: 20,
                endRadius: 460
            )
        }
        .ignoresSafeArea()
    }
}

// MARK: - Reusable Liquid Glass UI Components

struct WipaLogoView: View {
    let size: CGFloat

    var body: some View {
        if let image = WipaBrandAssets.logoImage {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .fill(WipaTheme.prismGradient)
                    .frame(width: size, height: size)
                Image(systemName: "waveform")
                    .font(.system(size: size * 0.48, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
    }
}

/// Glossy 3D Liquid Prism Mic Orb (matching the mockup hero & HUD orb)
struct WipaPrismOrbButton: View {
    let isRecording: Bool
    var size: CGFloat = 66
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(
                        isRecording
                            ? AnyShapeStyle(LinearGradient(colors: [WipaTheme.statusRecording, Color(nsColor: NSColor(hex: 0xBE123C))], startPoint: .topLeading, endPoint: .bottomTrailing))
                            : AnyShapeStyle(WipaTheme.prismGradient)
                    )
                    .frame(width: size, height: size)
                    .shadow(
                        color: (isRecording ? WipaTheme.statusRecording : WipaTheme.prismCobalt).opacity(0.45),
                        radius: 14,
                        y: 6
                    )

                // Top liquid-glass specular crescent reflection
                Ellipse()
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.58), Color.white.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: size * 0.72, height: size * 0.38)
                    .offset(y: -size * 0.22)

                Circle()
                    .strokeBorder(Color.white.opacity(0.45), lineWidth: 1.0)
                    .frame(width: size, height: size)

                Image(systemName: isRecording ? "stop.fill" : "mic.fill")
                    .font(.system(size: size * 0.36, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: Color.black.opacity(0.22), radius: 2, y: 1)
            }
        }
        .buttonStyle(.plain)
    }
}

struct WipaPillBadge: View {
    let text: String
    var icon: String? = nil
    let ink: Color
    let tint: Color

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .foregroundStyle(ink)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(tint)
        .overlay(
            Capsule()
                .strokeBorder(ink.opacity(0.22), lineWidth: 0.75)
        )
        .clipShape(Capsule())
    }
}

struct VisualEffectBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

enum WipaCardRole {
    case reading
    case hero
}

struct WipaSurfaceCardModifier: ViewModifier {
    @ObservedObject private var store = WipaStore.shared
    var cornerRadius: CGFloat = WipaTheme.cardRadius
    var padding: CGFloat = 18
    var role: WipaCardRole = .reading
    var highlightBorder: Color? = nil

    func body(content: Content) -> some View {
        let finish = store.settings.glassFinish
        let isHero = (role == .hero)
        let sheenAlpha = WipaTheme.sheenOpacity(for: finish) * (isHero ? 1.0 : 0.45)

        return content
            .padding(padding)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(WipaTheme.cardSurfaceTint(for: finish, isHero: isHero))

                    // Subtle liquid-glass top reflection sheen
                    LinearGradient(
                        colors: [Color.white.opacity(sheenAlpha), Color.clear],
                        startPoint: .top,
                        endPoint: .center
                    )
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .allowsHitTesting(false)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            highlightBorder.map { AnyShapeStyle($0) }
                                ?? (isHero ? AnyShapeStyle(WipaTheme.prismBorderGradient) : AnyShapeStyle(WipaTheme.borderHairline)),
                            lineWidth: (highlightBorder != nil || isHero) ? 1.15 : 1.0
                        )
                )
                .overlay(
                    // Crisp top 1px specular glass edge
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [WipaTheme.borderGlassTop.opacity(isHero ? 0.85 : 0.55), .clear, .clear],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.9
                        )
                )
                .shadow(
                    color: Color.black.opacity(isHero ? 0.14 : 0.08),
                    radius: isHero ? 18 : 10,
                    y: isHero ? 8 : 4
                )
            )
    }
}

extension View {
    func wipaCard(
        cornerRadius: CGFloat = WipaTheme.cardRadius,
        padding: CGFloat = 18,
        role: WipaCardRole = .reading,
        highlightBorder: Color? = nil
    ) -> some View {
        modifier(WipaSurfaceCardModifier(cornerRadius: cornerRadius, padding: padding, role: role, highlightBorder: highlightBorder))
    }

    /// Comfortable Thai-English long reading style (~1.68 line height, calm primary ink)
    func wipaReadingBody() -> some View {
        self
            .font(.system(size: 14.5))
            .lineSpacing(WipaTheme.thaiLineSpacing)
            .foregroundStyle(WipaTheme.textPrimary)
    }
}
