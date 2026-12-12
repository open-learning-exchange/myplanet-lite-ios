import SwiftUI
import PhotosUI
import UIKit

/// Android's enterprise finance: income, expenses and balance for a date range, the
/// transactions with their running balance, and up to two receipt images per transaction.
struct EnterpriseFinanceView: View {
    let client: EnterprisesClient
    let enterpriseId: String
    let isOffline: Bool
    /// Changes when the currency format is saved, so the amounts are formatted again.
    let currencyVersion: Int
    @State private var snapshot: FinanceSnapshot?
    @State private var errorKey: String?
    @State private var isLoading = false
    @State private var useRange = false
    @State private var startDate = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    @State private var endDate = Date()
    @State private var editing: FinanceEditTarget?
    @State private var pendingArchive: FinanceTransaction?
    @State private var viewingReceipt: FinanceReceiptViewer?

    private var currency: CurrencySettings { _ = currencyVersion; return CurrencySettings.load() }

    private var visible: [FinanceTransaction] {
        guard useRange else { return snapshot?.transactions ?? [] }
        let start = Int64(Calendar.current.startOfDay(for: startDate).timeIntervalSince1970 * 1000)
        let endDay = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: endDate)) ?? endDate
        let end = Int64(endDay.timeIntervalSince1970 * 1000)
        return (snapshot?.transactions ?? []).filter { $0.date >= start && $0.date < end }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(alignment: .leading, spacing: 12) {
                Text(LocalizedStringKey("dashboard_enterprise_finance_title")).font(.title2.weight(.semibold))
                if enterpriseId.isEmpty {
                    message("dashboard_enterprise_finance_select_enterprise")
                } else if isLoading && snapshot == nil {
                    Spacer(); ProgressView().frame(maxWidth: .infinity); Spacer()
                } else if let errorKey, snapshot == nil {
                    message(errorKey)
                } else {
                    filters
                    totals
                    if snapshot?.transactions.isEmpty == true {
                        message("dashboard_enterprise_finance_empty")
                    } else if visible.isEmpty {
                        message("dashboard_enterprise_finance_filter_empty")
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 10) { ForEach(visible) { row($0) } }
                                .padding(.bottom, 80)
                        }
                        .refreshable { await load() }
                    }
                }
            }
            .padding(.horizontal, 24)

            if snapshot?.canManage == true && !isOffline {
                Button { editing = FinanceEditTarget(transaction: nil) } label: {
                    Image("ic_add_24").resizable().renderingMode(.template)
                        .frame(width: 24, height: 24).foregroundColor(.white)
                        .frame(width: 56, height: 56).background(Circle().fill(Color("button_primary")))
                        .shadow(radius: 3)
                }
                .padding(24)
                .accessibilityLabel(Text(LocalizedStringKey("dashboard_enterprise_finance_add")))
            }
        }
        .task(id: "\(enterpriseId)|\(isOffline)") { await load() }
        .sheet(item: $editing) { target in
            if let snapshot {
                FinanceTransactionEditor(client: client, enterprise: snapshot.enterprise, transaction: target.transaction) {
                    Task { await load() }
                }
            }
        }
        .sheet(item: $viewingReceipt) { item in
            NavigationStack {
                Image(uiImage: item.image).resizable().scaledToFit().padding()
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(LocalizedStringKey("cancel")) { viewingReceipt = nil } } }
            }
        }
        .alert(LocalizedStringKey("dashboard_enterprise_finance_archive_confirmation"), isPresented: Binding(
            get: { pendingArchive != nil }, set: { if !$0 { pendingArchive = nil } }
        )) {
            Button(LocalizedStringKey("cancel"), role: .cancel) {}
            Button(LocalizedStringKey("teams_manage_delete"), role: .destructive) {
                if let item = pendingArchive {
                    Task {
                        try? await client.archiveTransaction(item)
                        await load()
                    }
                }
            }
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                DatePicker(LocalizedStringKey("dashboard_enterprise_finance_start_date"), selection: Binding(
                    get: { startDate }, set: { startDate = $0; useRange = true }
                ), displayedComponents: .date)
            }
            DatePicker(LocalizedStringKey("dashboard_enterprise_finance_end_date"), selection: Binding(
                get: { endDate }, set: { endDate = $0; useRange = true }
            ), displayedComponents: .date)
            if useRange {
                Button(LocalizedStringKey("dashboard_enterprise_finance_reset_dates")) { useRange = false }
                    .font(.footnote)
            }
        }
        .font(.subheadline)
    }

    private var totals: some View {
        let credits = visible.filter { $0.type == .credit }.reduce(0) { $0 + $1.amount }
        let debits = visible.filter { $0.type == .debit }.reduce(0) { $0 + $1.amount }
        return HStack(spacing: 8) {
            total("dashboard_enterprise_finance_total_credits", credits, color: .green)
            total("dashboard_enterprise_finance_total_debits", debits, color: .red)
            total("dashboard_enterprise_finance_total_balance", credits - debits, color: .primary)
        }
    }

    private func total(_ key: String, _ amount: Double, color: Color) -> some View {
        Text(String(format: String(localized: String.LocalizationValue(key)), currency.format(amount)))
            .font(.footnote.weight(.semibold)).foregroundColor(color)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).padding(8)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.gray.opacity(0.1)))
    }

    private func message(_ key: String) -> some View {
        VStack { Spacer(); Text(LocalizedStringKey(key)).foregroundColor(.gray).multilineTextAlignment(.center); Spacer() }
            .frame(maxWidth: .infinity)
    }

    private func row(_ item: FinanceTransaction) -> some View {
        let isCredit = item.type == .credit
        let amountKey = isCredit ? "dashboard_enterprise_finance_credit_format" : "dashboard_enterprise_finance_debit_format"
        return HStack(alignment: .top, spacing: 12) {
            Image(isCredit ? "ic_finance_income_24" : "ic_finance_expense_24")
                .resizable().renderingMode(.template).frame(width: 24, height: 24)
                .foregroundColor(isCredit ? .green : .red)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.description).font(.headline)
                Text(EnterpriseTasksView.dateText(item.date)).font(.caption).foregroundColor(.gray)
                Text(String(format: String(localized: "dashboard_enterprise_finance_row_balance"), currency.format(item.runningBalance)))
                    .font(.caption).foregroundColor(.gray)
                if !item.receipts.isEmpty {
                    HStack {
                        ForEach(item.receipts, id: \.self) { name in
                            Button { Task { await openReceipt(item, name) } } label: {
                                Label(name, systemImage: "doc.richtext").font(.caption).lineLimit(1)
                            }
                        }
                    }
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
                Text(String(format: String(localized: String.LocalizationValue(amountKey)), currency.format(item.amount)))
                    .font(.subheadline.weight(.semibold)).foregroundColor(isCredit ? .green : .red)
                if snapshot?.canManage == true && !isOffline {
                    Menu {
                        Button { editing = FinanceEditTarget(transaction: item) } label: {
                            Label { Text(LocalizedStringKey("dashboard_enterprise_finance_edit")) } icon: { Image("ic_dashboard_edit_24") }
                        }
                        Button(role: .destructive) { pendingArchive = item } label: {
                            Label { Text(LocalizedStringKey("teams_manage_delete")) } icon: { Image("ic_dashboard_delete_24") }
                        }
                    } label: {
                        Image("ic_more_vert_24").resizable().renderingMode(.template)
                            .frame(width: 22, height: 22).foregroundColor(.gray)
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).stroke(Color.gray.opacity(0.25)))
    }

    private func openReceipt(_ item: FinanceTransaction, _ name: String) async {
        guard let data = try? await client.receiptData(transactionId: item.id, name: name),
              let image = UIImage(data: data) else { return }
        viewingReceipt = FinanceReceiptViewer(image: image)
    }

    private func load() async {
        guard !enterpriseId.isEmpty, !isOffline else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            snapshot = try await client.finance(enterpriseId: enterpriseId)
            errorKey = nil
        } catch EnterpriseError.accessDenied {
            snapshot = nil
            errorKey = "dashboard_enterprise_finance_access_denied"
        } catch {
            snapshot = nil
            errorKey = "dashboard_enterprise_finance_error"
        }
    }
}

struct FinanceEditTarget: Identifiable {
    let transaction: FinanceTransaction?
    var id: String { transaction?.id ?? "new" }
}

struct FinanceReceiptViewer: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// Adds or edits a transaction: type, description, amount, date and up to two receipts.
struct FinanceTransactionEditor: View {
    let client: EnterprisesClient
    let enterprise: EnterpriseSummary
    let transaction: FinanceTransaction?
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var type: FinanceTransactionType = .credit
    @State private var description = ""
    @State private var amountText = ""
    @State private var date = Date()
    @State private var keptReceipts: [String] = []
    @State private var newReceipts: [FinanceReceipt] = []
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var isSaving = false
    @State private var errorKey: String?

    private var receiptCount: Int { keptReceipts.count + newReceipts.count }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("", selection: $type) {
                        ForEach(FinanceTransactionType.allCases) { Text(LocalizedStringKey($0.titleKey)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    TextField(LocalizedStringKey("dashboard_enterprise_finance_description"), text: $description)
                    TextField(LocalizedStringKey("dashboard_enterprise_finance_amount"), text: $amountText)
                        .keyboardType(.decimalPad)
                    DatePicker(LocalizedStringKey("calendar_choose_date"), selection: $date, displayedComponents: .date)
                }
                Section {
                    ForEach(keptReceipts, id: \.self) { name in
                        HStack {
                            Label(name, systemImage: "doc.richtext")
                            Spacer()
                            Button(role: .destructive) { keptReceipts.removeAll { $0 == name } } label: { Image(systemName: "xmark.circle") }
                        }
                    }
                    ForEach(newReceipts.indices, id: \.self) { index in
                        HStack {
                            Label(newReceipts[index].fileName, systemImage: "photo")
                            Spacer()
                            Button(role: .destructive) { newReceipts.remove(at: index) } label: { Image(systemName: "xmark.circle") }
                        }
                    }
                    if receiptCount < 2 {
                        PhotosPicker(selection: $pickerItems, maxSelectionCount: 2 - receiptCount, matching: .images) {
                            Label { Text(LocalizedStringKey("dashboard_enterprise_finance_add_receipt")) } icon: { Image("ic_enterprise_add_receipt_24") }
                        }
                    } else {
                        Text(LocalizedStringKey("dashboard_enterprise_finance_receipt_limit")).font(.footnote).foregroundColor(.gray)
                    }
                    Text(String(format: String(localized: "dashboard_enterprise_finance_receipts_selected"), receiptCount))
                        .font(.footnote).foregroundColor(.gray)
                }
                if let errorKey {
                    Section { Text(LocalizedStringKey(errorKey)).foregroundColor(.red) }
                }
            }
            .navigationTitle(LocalizedStringKey(transaction == nil ? "dashboard_enterprise_finance_add" : "dashboard_enterprise_finance_edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(LocalizedStringKey("cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving { ProgressView() } else {
                        Button(LocalizedStringKey("dashboard_enterprise_tasks_save")) { Task { await save() } }
                    }
                }
            }
        }
        .onAppear {
            guard let transaction, description.isEmpty else { return }
            type = transaction.type
            description = transaction.description
            amountText = String(format: "%.2f", transaction.amount)
            date = Date(timeIntervalSince1970: TimeInterval(transaction.date) / 1000)
            keptReceipts = transaction.receipts
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for item in items where receiptCount < 2 {
                    guard let data = try? await item.loadTransferable(type: Data.self),
                          let image = UIImage(data: data), let jpeg = image.jpegData(compressionQuality: 0.85) else { continue }
                    let stamp = Int64(Date().timeIntervalSince1970 * 1000)
                    newReceipts.append(FinanceReceipt(fileName: "receipt-\(stamp)-\(newReceipts.count).jpg", contentType: "image/jpeg", data: jpeg))
                }
                pickerItems = []
            }
        }
    }

    private var amount: Double? {
        Double(amountText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
    }

    private func save() async {
        guard !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let amount, amount > 0 else {
            errorKey = "dashboard_enterprise_finance_validation"
            return
        }
        isSaving = true
        defer { isSaving = false }
        do {
            try await client.saveTransaction(
                enterprise: enterprise, type: type, description: description, amount: amount,
                date: Int64(date.timeIntervalSince1970 * 1000), original: transaction,
                keptReceipts: keptReceipts, newReceipts: newReceipts
            )
            onSaved()
            dismiss()
        } catch EnterpriseError.conflict {
            errorKey = "dashboard_enterprise_finance_conflict"
        } catch {
            errorKey = "dashboard_enterprise_finance_save_error"
        }
    }
}
