import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct SettingsUsageCostView: View {
    @Environment(\.wipaIsNarrowContent) private var isCompactWindow
    @ObservedObject var tracker = AIUsageTracker.shared
    @ObservedObject var settingsStore = SettingsStore.shared

    @State private var period: UsagePeriodFilter = .thisMonth
    @State private var showClearConfirm = false
    @State private var exportNotice: String?

    private var summary: AIUsageSummary {
        tracker.summary(for: period)
    }

    private var thisMonthSummary: AIUsageSummary {
        tracker.summary(for: .thisMonth)
    }

    private var recent: [AIUsageEvent] {
        tracker.recentEvents(for: period, limit: 25)
    }

    private var currencyBinding: Binding<String> {
        Binding(
            get: { settingsStore.settings.usageCurrency },
            set: { settingsStore.settings.usageCurrency = $0 }
        )
    }

    private var isTHB: Bool {
        settingsStore.settings.usageCurrency == "THB"
    }

    private var effectiveUsdToThb: Double {
        tracker.effectiveUsdToThb
    }

    private var customRateBinding: Binding<Double> {
        Binding(
            get: { tracker.effectiveUsdToThb },
            set: { newValue in
                let clamped = min(200, max(1, newValue))
                settingsStore.settings.customUsdToThb = abs(clamped - tracker.pricing.usdToThb) < 0.01 ? 0.0 : clamped
            }
        )
    }

    private var budgetBinding: Binding<Double> {
        Binding(
            get: {
                let usd = settingsStore.settings.monthlyBudgetUSD
                if isTHB {
                    return ((usd * effectiveUsdToThb) * 100).rounded() / 100
                }
                return (usd * 100).rounded() / 100
            },
            set: { newValue in
                let clamped = max(0, newValue)
                if isTHB {
                    settingsStore.settings.monthlyBudgetUSD = clamped / effectiveUsdToThb
                } else {
                    settingsStore.settings.monthlyBudgetUSD = clamped
                }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerBar
            kpiGrid
            budgetGuardCard
            providerBreakdownCard
            featureBreakdownCard
            recentActivityCard
        }
        .alert(
            L10n.t("ล้างประวัติการใช้งาน AI ทั้งหมด?", "Clear all AI usage history?"),
            isPresented: $showClearConfirm
        ) {
            Button(L10n.t("ยกเลิก", "Cancel"), role: .cancel) {}
            Button(L10n.t("ล้างประวัติ", "Clear History"), role: .destructive) {
                tracker.clearHistory()
            }
        } message: {
            Text(L10n.t(
                "ข้อมูลบันทึกการใช้โทเค็นและประมาณการค่าใช้จ่ายทั้งหมดจะถูกลบ (ไม่กระทบประวัติการประชุมหรือคำศัพท์)",
                "All recorded token and estimated cost events will be deleted (meetings and dictionary are unaffected)."
            ))
        }
    }

    // MARK: - Header Controls

    private var headerBar: some View {
        let periodPicker = Picker("", selection: $period) {
            ForEach(UsagePeriodFilter.allCases) { p in
                Text(p.title).tag(p)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()

        let currencyPicker = Picker("", selection: currencyBinding) {
            Text("THB (฿)").tag("THB")
            Text("USD ($)").tag("USD")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 140)

        let exportButton = Button {
            exportCSV()
        } label: {
            Label("CSV", systemImage: "square.and.arrow.up")
                .font(.system(size: 11.5, weight: .semibold))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(summary.totalCalls == 0)

        let clearButton = Button(role: .destructive) {
            showClearConfirm = true
        } label: {
            Image(systemName: "trash")
                .font(.system(size: 11.5))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(!tracker.hasEvents)
        .help(L10n.t("ล้างประวัติการใช้งาน", "Clear usage history"))

        return Group {
            if isCompactWindow {
                VStack(alignment: .leading, spacing: 8) {
                    periodPicker
                        .frame(maxWidth: .infinity)
                    HStack(spacing: 8) {
                        currencyPicker
                        Spacer()
                        exportButton
                        clearButton
                    }
                }
            } else {
                HStack(spacing: 10) {
                    periodPicker
                        .frame(maxWidth: 320)
                    Spacer()
                    currencyPicker
                    exportButton
                    clearButton
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let exportNotice {
                Text(exportNotice)
                    .font(.caption2)
                    .foregroundStyle(WipaTheme.aiInk)
                    .offset(y: 18)
            }
        }
    }

    // MARK: - 4 KPI Cards

    private var kpiGrid: some View {
        let cards = Group {
            kpiCard(
                title: L10n.t("ค่า API โดยประมาณ", "Est. API Cost"),
                value: tracker.formatCurrency(summary.totalCostUSD),
                subtitle: L10n.t("เรียก API \(summary.apiCalls) ครั้ง", "\(summary.apiCalls) API calls"),
                icon: "dollarsign.circle.fill",
                tint: WipaTheme.aiInk
            )

            kpiCard(
                title: L10n.t("ประหยัดจาก Local", "Local Savings"),
                value: tracker.formatCurrency(summary.totalSavingsUSD),
                subtitle: L10n.t("รัน Local ฟรี \(summary.localCalls) ครั้ง", "\(summary.localCalls) free local calls"),
                icon: "leaf.fill",
                tint: WipaTheme.statusReady
            )

            kpiCard(
                title: L10n.t("จำนวนครั้งทั้งหมด", "Total Calls"),
                value: "\(summary.totalCalls)",
                subtitle: L10n.t(
                    "CLI \(summary.cliCalls) • พลาด \(summary.failedCalls)",
                    "CLI \(summary.cliCalls) • Failed \(summary.failedCalls)"
                ),
                icon: "bolt.fill",
                tint: WipaTheme.prismCobalt
            )

            kpiCard(
                title: L10n.t("โทเค็น & เสียงรวม", "Tokens & Audio"),
                value: AIUsageTracker.formatTokenCount(summary.totalTokens),
                subtitle: formatAudioAndImages(audioSeconds: summary.totalAudioSeconds, images: summary.totalImages),
                icon: "chart.bar.fill",
                tint: WipaTheme.agentIcon
            )
        }

        return Group {
            if isCompactWindow {
                let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
                LazyVGrid(columns: columns, spacing: 8) {
                    cards
                }
            } else {
                HStack(spacing: 10) {
                    cards
                }
            }
        }
    }

    private func kpiCard(title: String, value: String, subtitle: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(WipaTheme.textSecondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .foregroundStyle(WipaTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(subtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(WipaTheme.textTertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .wipaCard(cornerRadius: 12, padding: 12)
    }

    // MARK: - Monthly Budget Guard

    private var budgetGuardCard: some View {
        let budget = settingsStore.settings.monthlyBudgetUSD
        let spent = thisMonthSummary.totalCostUSD
        let ratio = budget > 0 ? min(1.0, spent / budget) : 0
        let isOver = budget > 0 && spent >= budget
        let isWarning = budget > 0 && spent >= budget * 0.8

        let titleLabel = HStack(spacing: 8) {
            Image(systemName: isOver ? "exclamationmark.triangle.fill" : "gauge.with.dots.needle.33percent")
                .foregroundStyle(isOver ? WipaTheme.statusRecording : (isWarning ? WipaTheme.agentIcon : WipaTheme.aiInk))
            Text(L10n.t("งบประมาณ API รายเดือน", "Monthly API Budget Guard"))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(WipaTheme.textPrimary)
        }
        let budgetControls = HStack(spacing: 6) {
            Text(isTHB ? L10n.t("งบ (฿):", "Budget (THB):") : L10n.t("งบ ($):", "Budget (USD):"))
                .font(.caption)
                .foregroundStyle(WipaTheme.textSecondary)
            TextField("0", value: budgetBinding, format: .number.precision(.fractionLength(0...2)))
                .textFieldStyle(.roundedBorder)
                .frame(width: 82)
                .controlSize(.small)
            Text(L10n.t("(0 = ไม่จำกัด)", "(0 = Off)"))
                .font(.caption2)
                .foregroundStyle(WipaTheme.textTertiary)
        }

        return VStack(alignment: .leading, spacing: 8) {
            if isCompactWindow {
                VStack(alignment: .leading, spacing: 6) {
                    titleLabel
                    budgetControls
                }
            } else {
                HStack(spacing: 8) {
                    titleLabel
                    Spacer()
                    budgetControls
                }
            }

            if budget > 0 {
                ProgressView(value: ratio)
                    .tint(isOver ? WipaTheme.statusRecording : (isWarning ? WipaTheme.agentIcon : WipaTheme.aiInk))
                Toggle(
                    L10n.t(
                        "หยุดเรียก Cloud API อัตโนมัติเมื่อถึงงบรายเดือน",
                        "Block paid cloud API calls automatically when cap is reached"
                    ),
                    isOn: $settingsStore.settings.enforceMonthlyBudgetCap
                )
                .font(.caption)
                Toggle(
                    L10n.t(
                        "สลับไปใช้โหมด Local อัตโนมัติเมื่อถึงงบ (แทนการหยุดทำงาน)",
                        "Auto-fallback to Local mode when cap is reached (instead of stopping)"
                    ),
                    isOn: $settingsStore.settings.fallbackToLocalOnBudgetCap
                )
                .font(.caption)
                HStack {
                    Text(L10n.t(
                        "ใช้ไปเดือนนี้ \(tracker.formatCurrency(spent)) จากงบ \(tracker.formatCurrency(budget)) (\(Int((spent / budget) * 100))%)",
                        "Spent \(tracker.formatCurrency(spent)) of \(tracker.formatCurrency(budget)) this month (\(Int((spent / budget) * 100))%)"
                    ))
                    .font(.caption)
                    .foregroundStyle(isOver ? WipaTheme.statusRecording : WipaTheme.textSecondary)
                    Spacer()
                    if isOver {
                        WipaPillBadge(
                            text: L10n.t("เกินงบรายเดือน", "Over Budget"),
                            icon: "exclamationmark.circle.fill",
                            ink: WipaTheme.statusRecording,
                            tint: WipaTheme.statusRecording.opacity(0.12)
                        )
                    }
                }
            }
        }
        .wipaCard(cornerRadius: 12, padding: 12)
    }

    // MARK: - Provider & Model Breakdown

    private var providerBreakdownCard: some View {
        let rateControls = HStack(spacing: 6) {
            Text(L10n.t("ราคาอ้างอิง \(tracker.pricing.updatedAt) • 1 USD =", "Ref \(tracker.pricing.updatedAt) • 1 USD ="))
                .font(.caption2)
                .foregroundStyle(WipaTheme.textTertiary)
                .lineLimit(1)
            TextField("34.5", value: customRateBinding, format: .number.precision(.fractionLength(0...2)))
                .textFieldStyle(.roundedBorder)
                .frame(width: 54)
                .controlSize(.mini)
            Text("฿")
                .font(.caption2)
                .foregroundStyle(WipaTheme.textTertiary)
            Button {
                tracker.reloadPricing()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10))
            }
            .buttonStyle(.borderless)
            .help(L10n.t("โหลดตารางราคาใหม่ (pricing_override.json)", "Reload pricing catalog (pricing_override.json)"))
        }

        return VStack(alignment: .leading, spacing: 10) {
            if isCompactWindow {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.t("แยกตาม Provider & โมเดล", "Breakdown by Provider & Model"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WipaTheme.textPrimary)
                    rateControls
                }
            } else {
                HStack {
                    Text(L10n.t("แยกตาม Provider & โมเดล", "Breakdown by Provider & Model"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WipaTheme.textPrimary)
                    Spacer()
                    rateControls
                }
            }

            if summary.byProvider.isEmpty {
                emptyStateRow
            } else {
                VStack(spacing: 6) {
                    ForEach(summary.byProvider) { row in
                        if isCompactWindow {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(AIUsageTracker.providerDisplayName(row.provider))
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(WipaTheme.textPrimary)
                                        .lineLimit(1)
                                    billingBadge(row.billingMode)
                                    Spacer(minLength: 4)
                                    providerCostLabel(row)
                                }
                                HStack(spacing: 6) {
                                    Text(row.model)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(WipaTheme.textSecondary)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text("\(row.calls) \(L10n.t("ครั้ง", "calls")) • \(rowMetricsText(row))")
                                        .font(.system(size: 10))
                                        .foregroundStyle(WipaTheme.textTertiary)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(WipaTheme.subtle))
                        } else {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(AIUsageTracker.providerDisplayName(row.provider))
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(WipaTheme.textPrimary)
                                        billingBadge(row.billingMode)
                                    }
                                    Text(row.model)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(WipaTheme.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("\(row.calls) \(L10n.t("ครั้ง", "calls"))")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(WipaTheme.textPrimary)
                                    Text(rowMetricsText(row))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(WipaTheme.textTertiary)
                                }
                                .frame(minWidth: 120, alignment: .trailing)

                                providerCostLabel(row)
                                    .frame(minWidth: 88, alignment: .trailing)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(WipaTheme.subtle))
                        }
                    }
                }
            }
        }
        .wipaCard(cornerRadius: 12, padding: 14)
    }

    private func providerCostLabel(_ row: ProviderUsageRow) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            if row.billingMode == .localFree {
                Text(L10n.t("ฟรี", "Free"))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(WipaTheme.statusReady)
                if row.savingsUSD > 0 {
                    Text(L10n.t("ประหยัด \(tracker.formatCurrency(row.savingsUSD))", "Saved \(tracker.formatCurrency(row.savingsUSD))"))
                        .font(.system(size: 10))
                        .foregroundStyle(WipaTheme.statusReady.opacity(0.85))
                }
            } else if row.billingMode == .cliSubscription {
                Text(L10n.t("รวมในแผน", "Plan"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WipaTheme.prismCobalt)
            } else {
                Text(tracker.formatCurrency(row.costUSD))
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(WipaTheme.textPrimary)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: - Feature Breakdown

    private var featureBreakdownCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t("แยกตามฟีเจอร์", "Breakdown by Feature"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(WipaTheme.textPrimary)

            if summary.byFeature.isEmpty {
                emptyStateRow
            } else {
                VStack(spacing: 6) {
                    ForEach(summary.byFeature) { row in
                        if isCompactWindow {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 8) {
                                    Image(systemName: row.feature.icon)
                                        .font(.system(size: 12))
                                        .foregroundStyle(WipaTheme.aiInk)
                                        .frame(width: 16)
                                    Text(row.feature.displayName)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(WipaTheme.textPrimary)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(row.costUSD > 0 ? tracker.formatCurrency(row.costUSD) : L10n.t("ฟรี", "Free"))
                                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(row.costUSD > 0 ? WipaTheme.textPrimary : WipaTheme.statusReady)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                                HStack(spacing: 6) {
                                    Text("\(row.calls) \(L10n.t("ครั้ง", "calls"))")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(WipaTheme.textSecondary)
                                    if row.totalTokens > 0 {
                                        Text("• \(AIUsageTracker.formatTokenCount(row.totalTokens)) \(L10n.t("โทเค็น", "tok"))")
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(WipaTheme.textTertiary)
                                    }
                                }
                                .padding(.leading, 24)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(WipaTheme.subtle))
                        } else {
                            HStack(spacing: 10) {
                                Image(systemName: row.feature.icon)
                                    .font(.system(size: 12))
                                    .foregroundStyle(WipaTheme.aiInk)
                                    .frame(width: 18)
                                Text(row.feature.displayName)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(WipaTheme.textPrimary)
                                Spacer()
                                Text("\(row.calls) \(L10n.t("ครั้ง", "calls"))")
                                    .font(.system(size: 11))
                                    .foregroundStyle(WipaTheme.textSecondary)
                                if row.totalTokens > 0 {
                                    Text("\(AIUsageTracker.formatTokenCount(row.totalTokens)) \(L10n.t("โทเค็น", "tok"))")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(WipaTheme.textTertiary)
                                        .frame(minWidth: 76, alignment: .trailing)
                                }
                                Text(row.costUSD > 0 ? tracker.formatCurrency(row.costUSD) : L10n.t("ฟรี", "Free"))
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(row.costUSD > 0 ? WipaTheme.textPrimary : WipaTheme.statusReady)
                                    .frame(minWidth: 74, alignment: .trailing)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(WipaTheme.subtle))
                        }
                    }
                }
            }
        }
        .wipaCard(cornerRadius: 12, padding: 14)
    }

    // MARK: - Recent Activity

    private var recentActivityCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if isCompactWindow {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("รายการล่าสุด (25 รายการ)", "Recent Activity (Last 25)"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WipaTheme.textPrimary)
                    Text(L10n.t("บันทึกอัตโนมัติทุกครั้งที่เรียก AI / ASR / OCR", "Logged automatically on every AI / ASR / OCR call"))
                        .font(.caption2)
                        .foregroundStyle(WipaTheme.textTertiary)
                }
            } else {
                HStack {
                    Text(L10n.t("รายการล่าสุด (25 รายการ)", "Recent Activity (Last 25)"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WipaTheme.textPrimary)
                    Spacer()
                    Text(L10n.t("บันทึกอัตโนมัติทุกครั้งที่เรียก AI / ASR / OCR", "Logged automatically on every AI / ASR / OCR call"))
                        .font(.caption2)
                        .foregroundStyle(WipaTheme.textTertiary)
                }
            }

            if recent.isEmpty {
                emptyStateRow
            } else {
                VStack(spacing: isCompactWindow ? 6 : 4) {
                    ForEach(recent) { ev in
                        if isCompactWindow {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(ev.status == .success ? WipaTheme.statusReady : WipaTheme.statusRecording)
                                        .frame(width: 6, height: 6)
                                    Text(ev.feature.displayName)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(WipaTheme.textPrimary)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(ev.billingMode == .apiMetered ? tracker.formatCurrency(ev.estimatedCostUSD) : ev.billingMode.badgeText)
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(ev.billingMode == .localFree ? WipaTheme.statusReady : WipaTheme.textPrimary)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                                HStack(spacing: 6) {
                                    Text(ev.timestamp, format: .dateTime.day().month().hour().minute())
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(WipaTheme.textTertiary)
                                        .fixedSize(horizontal: true, vertical: false)
                                    Text("• \(ev.model)")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(WipaTheme.textSecondary)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    if ev.totalTokens > 0 {
                                        Text("\(ev.isEstimated ? "~" : "")\(AIUsageTracker.formatTokenCount(ev.totalTokens))")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(WipaTheme.textTertiary)
                                    } else if ev.audioSeconds > 0 {
                                        Text(String(format: "%.0f%@", ev.audioSeconds, L10n.t("วิ", "s")))
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(WipaTheme.textTertiary)
                                    }
                                    Text("\(ev.latencyMs)ms")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(WipaTheme.textTertiary)
                                }
                                .padding(.leading, 12)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(WipaTheme.subtle.opacity(0.6)))
                        } else {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(ev.status == .success ? WipaTheme.statusReady : WipaTheme.statusRecording)
                                    .frame(width: 6, height: 6)
                                Text(ev.timestamp, format: .dateTime.day().month().hour().minute())
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(WipaTheme.textTertiary)
                                    .frame(width: 96, alignment: .leading)
                                Text(ev.feature.displayName)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(WipaTheme.textPrimary)
                                    .lineLimit(1)
                                Text("• \(ev.model)")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(WipaTheme.textSecondary)
                                    .lineLimit(1)
                                Spacer()
                                if ev.totalTokens > 0 {
                                    Text("\(ev.isEstimated ? "~" : "")\(AIUsageTracker.formatTokenCount(ev.totalTokens)) \(L10n.t("โทเค็น", "tok"))")
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(WipaTheme.textTertiary)
                                } else if ev.audioSeconds > 0 {
                                    Text(String(format: "%.0f%@", ev.audioSeconds, L10n.t("วิ", "s")))
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(WipaTheme.textTertiary)
                                }
                                Text("\(ev.latencyMs)ms")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(WipaTheme.textTertiary)
                                    .frame(width: 52, alignment: .trailing)
                                    .fixedSize(horizontal: true, vertical: false)
                                Text(ev.billingMode == .apiMetered ? tracker.formatCurrency(ev.estimatedCostUSD) : ev.billingMode.badgeText)
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(ev.billingMode == .localFree ? WipaTheme.statusReady : WipaTheme.textPrimary)
                                    .frame(width: 68, alignment: .trailing)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                        }
                    }
                }
            }
        }
        .wipaCard(cornerRadius: 12, padding: 14)
    }

    // MARK: - Helpers

    private var emptyStateRow: some View {
        Text(L10n.t(
            "ยังไม่มีข้อมูลการใช้งานในช่วงเวลานี้ — เริ่มพิมพ์ด้วยเสียง สรุปประชุม หรืออ่านสไลด์เพื่อให้ Wipa บันทึกให้อัตโนมัติ",
            "No usage recorded in this period yet — dictate, summarize a meeting, or run Slide OCR to populate automatically."
        ))
        .font(.caption)
        .foregroundStyle(WipaTheme.textTertiary)
        .padding(.vertical, 8)
    }

    private func billingBadge(_ mode: AIBillingMode) -> some View {
        let color: Color = {
            switch mode {
            case .apiMetered: return WipaTheme.aiInk
            case .localFree: return WipaTheme.statusReady
            case .cliSubscription: return WipaTheme.prismCobalt
            }
        }()
        return Text(mode.badgeText)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    private func rowMetricsText(_ row: ProviderUsageRow) -> String {
        var parts: [String] = []
        if row.inputTokens + row.outputTokens > 0 {
            parts.append("\(AIUsageTracker.formatTokenCount(row.inputTokens)) \(L10n.t("เข้า", "in")) / \(AIUsageTracker.formatTokenCount(row.outputTokens)) \(L10n.t("ออก", "out"))")
        }
        if row.audioSeconds > 0 {
            parts.append(String(format: "%.1f %@", row.audioSeconds / 60.0, L10n.t("นาที", "min")))
        }
        if row.imageCount > 0 {
            parts.append("\(row.imageCount) \(L10n.t("ภาพ", "img"))")
        }
        return parts.isEmpty ? "—" : parts.joined(separator: " • ")
    }

    private func formatAudioAndImages(audioSeconds: Double, images: Int) -> String {
        let mins = audioSeconds / 60.0
        if mins > 0 && images > 0 {
            return String(format: "%.1f %@ • %d %@", mins, L10n.t("นาที", "min"), images, L10n.t("ภาพ", "img"))
        } else if mins > 0 {
            return String(format: "%.1f %@", mins, L10n.t("นาทีเสียง", "min audio"))
        } else if images > 0 {
            return "\(images) \(L10n.t("สไลด์ OCR", "slides OCR"))"
        }
        return L10n.t("ข้อความล้วน", "Text only")
    }

    private func exportCSV() {
        let csv = tracker.exportCSVString(for: period)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "wipa-ai-usage-\(period.rawValue).csv"
        if panel.runModal() == .OK, let url = panel.url {
            try? csv.write(to: url, atomically: true, encoding: .utf8)
            exportNotice = L10n.t("ส่งออก CSV แล้ว", "Exported CSV")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                exportNotice = nil
            }
        }
    }
}
