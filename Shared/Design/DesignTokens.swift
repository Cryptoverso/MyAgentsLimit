import SwiftUI
import AppKit

/// MyAgentsLimit design tokens -> single source of truth for the window app chrome
/// (sidebar, cards, panels, typo, spacing, motion).
///
/// Scope : window app only. Does NOT apply to the menu bar, popover, or widget,
/// which keep their existing identity.
///
/// Cohabits with user themes (`ThemeColors` + presets default/neon/pastel/monochrome)
/// which continue to color *only* the data points (gauges, pacing dots, metric
/// values). The chrome stays constant regardless of the active theme.
///
/// Reference -> `docs/design/MASTER.md`
enum DS {

    // MARK: - Palette (Chrome)

    enum Palette {
        // Warm dark ramp (MyAgentsLimit rebrand - see rebrand.html):
        // brown-tinted neutrals instead of the old pure-grey ramp.
        // L0 (window) -> bgBase. L1 (panels) -> bgElevated. L2 (tiles) -> bgPanel.
        static let bgBase     = Color(hex: "#141110") // L0 desk
        static let bgElevated = Color(hex: "#201C19") // L1 window
        static let bgPanel    = Color(hex: "#2A2521") // L2 surface
        static let bgOverlay  = Color(hex: "#322C27") // surface-2
        static let bgHover    = Color(hex: "#322C27")
        static let bgActive   = Color(hex: "#3A332D") // surface-3

        // Ambient gradient -> top-left lift (L1) -> bottom-right floor (L0)
        static let gradientTopLeft     = Color(hex: "#201C19")
        static let gradientBottomRight = Color(hex: "#141110")

        // Glass - warm tint (rgba(240,222,205,...) from the rebrand spec)
        // instead of pure white.
        static let glassFill     = Color(hex: "#F0DECD").opacity(0.03)
        static let glassFillHi   = Color(hex: "#F0DECD").opacity(0.06)
        static let glassBorder   = Color(hex: "#F0DECD").opacity(0.09)
        static let glassBorderHi = Color(hex: "#F0DECD").opacity(0.16)
        static let glassBorderLo = Color(hex: "#F0DECD").opacity(0.05)

        // Text -> warm off-white ramp from the rebrand spec
        static let textPrimary   = Color(hex: "#ECE5DC")
        static let textSecondary = Color(hex: "#B3A89B")
        static let textTertiary  = Color(hex: "#7D7368")
        static let textDisabled  = Color(hex: "#7D7368").opacity(0.4)

        // Provider accents (rebrand): Claude = ember orange (also the brand
        // accent), Codex = sage green, Kimi = periwinkle blue.
        static let accentClaude = Color(hex: "#E8956D")
        static let accentCodex  = Color(hex: "#9FCE9A")
        static let accentKimi   = Color(hex: "#A3B8F0")

        // Module accents -> Overview = brand ember, History = periwinkle,
        // Settings = warm sand.
        static let accentStats    = Color(hex: "#E8956D")
        static let accentHistory  = Color(hex: "#A3B8F0")
        static let accentSettings = Color(hex: "#E5C07B")

        // Brand ember variants (for pressed / light states on primary actions)
        static let brandPrimary  = Color(hex: "#E8956D")
        static let brandPressed  = Color(hex: "#DA7756")
        static let brandLight    = Color(hex: "#F0AB88")

        // Semantic states (notifications, banners, errors) - warm ramp.
        static let semanticSuccess = Color(hex: "#A6D189")
        static let semanticWarning = Color(hex: "#E5C07B")
        static let semanticError   = Color(hex: "#E78284")
        static let semanticInfo    = Color(hex: "#A3B8F0")

        /// Provider accent by agent (logo tiles, sidebar dots, pickers).
        static func accent(for provider: AgentProvider) -> Color {
            switch provider {
            case .claude: return accentClaude
            case .codex:  return accentCodex
            case .kimi:   return accentKimi
            }
        }
    }

    // MARK: - Spacing

    /// Base 4pt, multiplicative scale. A card uses a single internal padding
    /// level (`.md` by default); sub-groups breathe with `.xs`/`.sm`.
    enum Spacing {
        static let xxs:  CGFloat = 4
        static let xs:   CGFloat = 8
        static let sm:   CGFloat = 12
        static let md:   CGFloat = 16
        static let lg:   CGFloat = 24
        static let xl:   CGFloat = 32
        static let xxl:  CGFloat = 48
        static let xxxl: CGFloat = 64
    }

    // MARK: - Radii

    /// Rule : larger surface -> larger radius. Tightened from the original
    /// soft-glass scale -> pulled values down to read more crisp / less
    /// "pill-y" without going full sharp-edged.
    enum Radius {
        static let input:  CGFloat = 6
        static let small:  CGFloat = 8
        static let card:   CGFloat = 10
        static let cardLg: CGFloat = 14  // rebrand card radius
        static let modal:  CGFloat = 16
        static let pill:   CGFloat = 100
    }

    // MARK: - Layout

    /// Hard-coded layout dimensions for top-level windows / panels.
    /// Centralised so the onboarding (and future panels) read from a single
    /// source instead of magic numbers in `MainAppView`.
    enum Layout {
        /// Onboarding window - 16:10 macbook-style ratio. Sized to feel
        /// present on a MacBook display without going fullscreen. The user
        /// passes through this once at first launch (and again if they
        /// reset onboarding from Settings). Designed to fit a 2x2 cards
        /// grid next to a left-side hero column.
        static let onboardingWindow = CGSize(width: 1080, height: 675)
        /// Dashboard default size (rebrand shell: 244pt sidebar + content).
        static let mainWindow = CGSize(width: 1080, height: 720)
        /// Dashboard minimum: below this the sidebar rows and the Overview
        /// bars start to collide (Docker-style floor so the layout never
        /// breaks instead of allowing a crushed window).
        static let mainWindowMin = CGSize(width: 920, height: 580)
    }

    // MARK: - Shadows

    /// Shadow token -> deep but soft, glass-compatible.
    /// Low alpha + large blur so shadows never look hard on dark chrome.
    struct ShadowToken {
        let radius: CGFloat
        let y: CGFloat
        let alpha: Double

        var color: Color { Color.black.opacity(alpha) }
    }

    enum Shadow {
        static let flat   = ShadowToken(radius: 0,  y: 0,  alpha: 0)
        static let subtle = ShadowToken(radius: 12, y: 4,  alpha: 0.12)
        static let lift   = ShadowToken(radius: 24, y: 8,  alpha: 0.20)
        static let elev   = ShadowToken(radius: 48, y: 16, alpha: 0.32)
    }

    /// Arc-like glow -> halo bleeding from the border on hover/focus.
    /// Apply via `.dsGlow(color:strong:)` below.
    enum Glow {
        static let subtle = ShadowToken(radius: 16, y: 0, alpha: 0.25)
        static let strong = ShadowToken(radius: 24, y: 0, alpha: 0.40)
    }

    /// Binary toggle for the popover and monitoring glow / halo effect.
    /// `.glow` keeps the default neon look, `.flat` removes every shadow on
    /// gauges, metric text, and pacing tiles. Driven via a single environment
    /// value so toggling the setting applies everywhere immediately.
    enum GlowIntensity: String, CaseIterable, Identifiable, Hashable {
        case glow
        case flat

        public var id: String { rawValue }

        var radiusMultiplier: CGFloat {
            self == .glow ? 1.0 : 0.0
        }

        var opacityMultiplier: Double {
            self == .glow ? 1.0 : 0.0
        }

        var localizedLabel: String {
            switch self {
            case .glow: return String(localized: "settings.glow.mode.glow")
            case .flat: return String(localized: "settings.glow.mode.flat")
            }
        }
    }

    // MARK: - Motion

    enum Duration {
        static let fast:  Double = 0.18   // micro hover, cursor changes
        static let base:  Double = 0.24   // default transitions
        static let slow:  Double = 0.40   // section changes, slide-ins
        static let xslow: Double = 0.60   // rare, hero entrances
    }

    enum Motion {
        // Standard easings
        static let easeOut   = Animation.easeOut(duration: Duration.base)
        static let easeIn    = Animation.easeIn(duration: Duration.base)
        static let easeInOut = Animation.easeInOut(duration: Duration.base)

        // Arc-like "liquid" springs
        static let springSnap   = Animation.spring(response: 0.30, dampingFraction: 0.90) // hover / press
        static let springLiquid = Animation.spring(response: 0.50, dampingFraction: 0.80) // section change
        static let springSoft   = Animation.spring(response: 0.70, dampingFraction: 0.85) // modal entry

        // Live metrics pulse (2s, never-ending, subtle)
        static let shimmerPulse = Animation
            .easeInOut(duration: 2.0)
            .repeatForever(autoreverses: true)
    }

    // MARK: - Typography

    /// Scale typographique. On s'appuie sur `.system` (SF Pro / SF Pro Display /
    /// SF Mono) pour zéro dépendance. Inter Display reste l'ambition long-terme
    /// mentionnée dans le MASTER.md -> on ship le font avec le bundle quand on
    /// veut le basculer, sans toucher aux call sites.
    enum Typography {
        static let display      = Font.system(size: 34, weight: .bold).leading(.tight)
        static let title1       = Font.system(size: 22, weight: .semibold)
        static let title2       = Font.system(size: 17, weight: .semibold)
        static let body         = Font.system(size: 13, weight: .regular)
        static let label        = Font.system(size: 11, weight: .medium)
        static let micro        = Font.system(size: 10, weight: .medium)
        static let metricLarge  = Font.system(size: 28, weight: .semibold, design: .monospaced)
        static let metricInline = Font.system(size: 13, weight: .regular, design: .monospaced)
    }
}

// MARK: - View modifiers

extension View {
    /// Apply a `DS.Shadow` / `DS.Glow` token directly.
    func dsShadow(_ token: DS.ShadowToken) -> some View {
        self.shadow(color: token.color, radius: token.radius, x: 0, y: token.y)
    }

    /// Tinted Arc-like glow using an arbitrary color (usually module accent).
    func dsGlow(color: Color, token: DS.ShadowToken = DS.Glow.subtle) -> some View {
        self.shadow(color: color.opacity(token.alpha), radius: token.radius, x: 0, y: token.y)
    }

    /// Standard glass surface : `bgElevated` at partial alpha, `.ultraThinMaterial`
    /// underneath for the blur, a soft inner border on top.
    func dsGlass(radius: CGFloat = DS.Radius.card) -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: radius)
                    .fill(DS.Palette.bgElevated.opacity(0.72))
                    .background(
                        .ultraThinMaterial,
                        in: RoundedRectangle(cornerRadius: radius)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius)
                    .stroke(DS.Palette.glassBorder, lineWidth: 1)
            )
    }

    /// Full-bleed ambient gradient used as the window root background.
    func dsWindowBackground() -> some View {
        self.background(
            LinearGradient(
                colors: [DS.Palette.gradientTopLeft, DS.Palette.gradientBottomRight],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        )
    }

    /// Cursor-aware highlight ready for card hover. Pass a bound CGPoint
    /// updated via `.onContinuousHover`; the overlay draws a soft radial
    /// spotlight that follows the cursor, Arc-style.
    func dsSpotlight(at point: CGPoint?, tint: Color = .white) -> some View {
        self.overlay {
            GeometryReader { geo in
                if let p = point {
                    RadialGradient(
                        colors: [tint.opacity(0.08), .clear],
                        center: UnitPoint(
                            x: p.x / max(geo.size.width, 1),
                            y: p.y / max(geo.size.height, 1)
                        ),
                        startRadius: 0,
                        endRadius: 140
                    )
                    .blendMode(.plusLighter)
                    .allowsHitTesting(false)
                }
            }
        }
    }
}
