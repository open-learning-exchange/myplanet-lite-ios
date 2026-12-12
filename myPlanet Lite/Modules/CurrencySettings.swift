import SwiftUI

/// Android's currency format for enterprise finances: currency, symbol, thousands and decimal
/// separators. Planet's default currency is the quetzal (GTQ, "Q").
struct CurrencySettings: Equatable {
    var code: String
    var symbol: String
    var grouping: String
    var decimal: String

    private static let codeKey = "finance_currency_code"
    private static let symbolKey = "finance_currency_symbol"
    private static let groupingKey = "finance_currency_grouping_separator"
    private static let decimalKey = "finance_currency_decimal_separator"
    static let defaultCode = "GTQ"

    static func load() -> CurrencySettings {
        let defaults = UserDefaults.standard
        let code = defaults.string(forKey: codeKey).flatMap { Locale.commonISOCurrencyCodes.contains($0) ? $0 : nil } ?? defaultCode
        let preferred = preferredSymbol(code)
        let saved = defaults.string(forKey: symbolKey)
        let symbol = saved.flatMap {
            !$0.isEmpty && $0.caseInsensitiveCompare(code) != .orderedSame && $0.count <= preferred.count ? $0 : nil
        } ?? preferred
        let formatter = NumberFormatter()
        formatter.locale = .current
        return CurrencySettings(
            code: code, symbol: symbol,
            grouping: defaults.string(forKey: groupingKey) ?? formatter.groupingSeparator ?? ",",
            decimal: defaults.string(forKey: decimalKey) ?? formatter.decimalSeparator ?? "."
        )
    }

    func save() {
        let defaults = UserDefaults.standard
        defaults.set(code, forKey: Self.codeKey)
        defaults.set(symbol, forKey: Self.symbolKey)
        defaults.set(grouping, forKey: Self.groupingKey)
        defaults.set(decimal, forKey: Self.decimalKey)
    }

    func format(_ amount: Double) -> String {
        let rounded = (abs(amount) * 100).rounded() / 100
        let text = String(format: "%.2f", rounded)
        let parts = text.split(separator: ".")
        var integer = String(parts[0])
        var groups: [String] = []
        while integer.count > 3 {
            groups.insert(String(integer.suffix(3)), at: 0)
            integer.removeLast(3)
        }
        groups.insert(integer, at: 0)
        let sign = amount < 0 && rounded > 0 ? "-" : ""
        return "\(sign)\(symbol)\(groups.joined(separator: grouping))\(decimal)\(parts.count > 1 ? String(parts[1]) : "00")"
    }

    /// The shortest symbol any region uses for the currency, like Android.
    static func preferredSymbol(_ code: String) -> String {
        if code == defaultCode { return "Q" }
        var best: String?
        for identifier in Locale.availableIdentifiers {
            let locale = Locale(identifier: identifier)
            guard locale.currency?.identifier == code, let symbol = locale.currencySymbol,
                  !symbol.isEmpty, symbol.caseInsensitiveCompare(code) != .orderedSame else { continue }
            if best == nil || symbol.count < best!.count || (symbol.count == best!.count && symbol < best!) { best = symbol }
        }
        return best ?? code
    }
}

/// The settings drawer's currency dialog.
struct CurrencySettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var settings = CurrencySettings.load()
    private let separators: [(value: String, key: String)] = [
        (".", "dashboard_settings_currency_separator_dot"),
        (",", "dashboard_settings_currency_separator_comma"),
        (" ", "dashboard_settings_currency_separator_space"),
        ("'", "dashboard_settings_currency_separator_apostrophe")
    ]

    private var codes: [String] {
        Locale.commonISOCurrencyCodes.sorted {
            (Locale.current.localizedString(forCurrencyCode: $0) ?? $0) < (Locale.current.localizedString(forCurrencyCode: $1) ?? $1)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker(LocalizedStringKey("dashboard_settings_currency_type"), selection: Binding(
                    get: { settings.code },
                    set: { settings.code = $0; settings.symbol = CurrencySettings.preferredSymbol($0) }
                )) {
                    ForEach(codes, id: \.self) { code in
                        Text("\(Locale.current.localizedString(forCurrencyCode: code) ?? code) (\(code))").tag(code)
                    }
                }
                Picker(LocalizedStringKey("dashboard_settings_currency_grouping"), selection: $settings.grouping) {
                    ForEach(separators.indices, id: \.self) { index in
                        Text(LocalizedStringKey(separators[index].key)).tag(separators[index].value)
                    }
                }
                Picker(LocalizedStringKey("dashboard_settings_currency_decimal"), selection: $settings.decimal) {
                    ForEach(separators.indices, id: \.self) { index in
                        Text(LocalizedStringKey(separators[index].key)).tag(separators[index].value)
                    }
                }
                Text(String(format: String(localized: "dashboard_settings_currency_preview"), settings.format(1234567.89)))
                if settings.grouping == settings.decimal {
                    Text(LocalizedStringKey("dashboard_settings_currency_separators_different")).foregroundColor(.red)
                }
            }
            .navigationTitle(LocalizedStringKey("dashboard_settings_currency_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(LocalizedStringKey("cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(LocalizedStringKey("dashboard_enterprise_tasks_save")) {
                        settings.save()
                        dismiss()
                    }
                    .disabled(settings.grouping == settings.decimal)
                }
            }
        }
    }
}
