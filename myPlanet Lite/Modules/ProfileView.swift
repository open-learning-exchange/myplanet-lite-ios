import SwiftUI
import PhotosUI

struct ProfileView: View {
    let baseURL: String
    let username: String
    @Environment(\.dismiss) private var dismiss
    @AppStorage("auth_session") private var cookie = ""
    @AppStorage("remembered_username") private var savedUsername = ""
    @AppStorage("remembered_password") private var savedPassword = ""
    @AppStorage("avatar_image_base64") private var dashboardAvatar = ""
    @AppStorage("profile_display_name") private var dashboardName = ""
    @State private var document: ProfileDocument?
    @State private var avatarData: Data?
    @State private var photoItem: PhotosPickerItem?
    @State private var firstName = ""
    @State private var middleName = ""
    @State private var lastName = ""
    @State private var email = ""
    @State private var phone = ""
    @State private var gender = ""
    @State private var birthDate = Date()
    @State private var hasBirthDate = false
    @State private var language = "en"
    @State private var level = "Beginner"
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var message: String?

    private let languages = [("English", "en"), ("Español", "es"), ("Français", "fr"), ("Português", "pt"), ("العربية", "ar"), ("Soomaali", "so"), ("नेपाली", "ne"), ("हिन्दी", "hi")]
    private let levels = ["Beginner", "Intermediate", "Advanced", "Expert"]

    var body: some View {
        NavigationStack {
            Group {
                if isLoading { ProgressView() } else { form }
            }
            .navigationTitle("profile_title")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("cancel") { dismiss() } } }
            .task { await load() }
            .onChange(of: photoItem) { _, item in Task { await loadImage(item) } }
            .alert("profile_title", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) { message = nil }
            } message: { Text(message ?? "") }
        }
    }

    /// Planet may store "Female", "female" or the translated word; anything else stays unselected, as on Android.
    private static func normalizedGender(_ stored: String) -> String {
        let value = stored.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for option in ["female", "male", "other"] {
            let translated = NSLocalizedString("profile_gender_\(option)", comment: "").lowercased()
            if value == option || value == translated { return option }
        }
        return ""
    }

    private var form: some View {
        Form {
            Section("profile_account") {
                Text("@\(username)").foregroundColor(.secondary)
                if let data = avatarData, let image = UIImage(data: data) {
                    HStack(spacing: 24) {
                        Image(uiImage: image).resizable().scaledToFill().frame(width: 96, height: 96).clipShape(Circle())
                        Image(uiImage: image).resizable().scaledToFill().frame(width: 96, height: 96).clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
                PhotosPicker(selection: $photoItem, matching: .images) { Label("profile_choose_avatar", systemImage: "photo") }
            }
            Section("profile_personal") {
                TextField("profile_first_name", text: $firstName)
                TextField("profile_middle_name", text: $middleName)
                TextField("profile_last_name", text: $lastName)
                // Always-visible choices, like Android's radio buttons (Female, Male, Other).
                VStack(alignment: .leading, spacing: 10) {
                    Text("profile_gender").font(.subheadline.bold())
                    ForEach([("female", "profile_gender_female"), ("male", "profile_gender_male"),
                             ("other", "profile_gender_other")], id: \.0) { value, key in
                        Button { gender = value } label: {
                            HStack(spacing: 10) {
                                Image(systemName: gender == value ? "largecircle.fill.circle" : "circle")
                                    .foregroundColor(gender == value ? Color("button_primary") : .gray)
                                Text(LocalizedStringKey(key)).foregroundColor(.primary)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(gender == value ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
                DatePicker("profile_birth_date", selection: $birthDate, in: ...Date(), displayedComponents: .date)
                    .onChange(of: birthDate) { _, _ in hasBirthDate = true }
            }
            Section("profile_contact") {
                TextField("profile_email", text: $email).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                TextField("profile_phone", text: $phone).keyboardType(.phonePad)
            }
            Section("profile_learning") {
                Picker("profile_language", selection: $language) {
                    ForEach(languages, id: \.1) { Text($0.0).tag($0.1) }
                }
                Picker("profile_level", selection: $level) {
                    ForEach(levels, id: \.self) { canonicalLevel in
                        Text(levelLabel(canonicalLevel, languageCode: language))
                            .tag(canonicalLevel)
                    }
                }
            }
            Button { Task { await save() } } label: {
                HStack { Spacer(); if isSaving { ProgressView() }; Text("profile_save"); Spacer() }
            }.disabled(isSaving || document == nil)
        }
    }

    @MainActor private func load() async {
        isLoading = true
        defer { isLoading = false }
        let client = ProfileClient()
        do {
            if !savedUsername.isEmpty && !savedPassword.isEmpty {
                cookie = try await client.renewSession(baseURL: baseURL, username: savedUsername, password: savedPassword)
            }
            let remote = try await client.fetch(baseURL: baseURL, username: username, cookie: cookie)
            var avatar: Data?
            if remote.fields["_attachments"]?.objectValue?["img"] != nil {
                avatar = try? await client.fetchAvatar(baseURL: baseURL, username: username, cookie: cookie)
            }
            ProfileCache.save(remote, avatar: avatar, username: username)
            apply(remote, avatar: avatar)
        } catch {
            if let cached = ProfileCache.load(username: username) { apply(cached.0, avatar: cached.1) }
            else { message = error.localizedDescription }
        }
    }

    @MainActor private func save() async {
        guard var updated = document, !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        updated.fields["_id"] = .string("org.couchdb.user:\(username)")
        updated.fields["name"] = .string(username)
        if updated.fields["type"] == nil { updated.fields["type"] = .string("user") }
        updated.setOptional("firstName", firstName); updated.fields["middleName"] = .string(middleName)
        updated.setOptional("lastName", lastName); updated.setOptional("email", email); updated.setOptional("phoneNumber", phone)
        updated.setOptional("gender", gender)
        let languageLabel = languages.first(where: { $0.1 == language })?.0 ?? ""
        updated.setOptional("language", languageLabel); updated.setOptional("level", level)
        if hasBirthDate {
            updated.fields["birthDate"] = .string(ProfileBirthDateCodec.string(from: birthDate))
            updated.fields["birthYear"] = .string(ProfileBirthDateCodec.birthYear(from: birthDate))
            updated.fields["age"] = .string(ProfileBirthDateCodec.age(from: birthDate))
        } else { ["birthDate", "birthYear", "age"].forEach { updated.fields.removeValue(forKey: $0) } }
        if let avatarData { updated.setAvatar(base64: avatarData.base64EncodedString()) }
        do {
            let result = try await ProfileClient().save(updated, baseURL: baseURL, username: username, cookie: cookie)
            updated.fields["_rev"] = .string(result.rev); document = updated
            ProfileCache.save(updated, avatar: avatarData, username: username)
            dashboardAvatar = avatarData?.base64EncodedString() ?? ""
            dashboardName = [firstName, middleName, lastName].filter { !$0.isEmpty }.joined(separator: " ")
            message = NSLocalizedString("profile_updated", comment: "")
        } catch ProfileClientError.conflict {
            await load(); message = ProfileClientError.conflict.localizedDescription
        } catch { message = error.localizedDescription }
    }

    @MainActor private func apply(_ value: ProfileDocument, avatar: Data?) {
        document = value; avatarData = avatar
        firstName = value[string: "firstName"]; middleName = value[string: "middleName"]; lastName = value[string: "lastName"]
        email = value[string: "email"]; phone = value[string: "phoneNumber"]; gender = Self.normalizedGender(value[string: "gender"])
        language = languageCode(value[string: "language"]); level = canonicalLevel(value[string: "level"])
        if let date = ProfileBirthDateCodec.date(from: value[string: "birthDate"]) {
            birthDate = date
            hasBirthDate = true
        } else {
            hasBirthDate = false
        }
    }

    @MainActor private func loadImage(_ item: PhotosPickerItem?) async {
        guard let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
        let side = min(image.size.width, image.size.height), origin = CGPoint(x: (image.size.width-side)/2, y: (image.size.height-side)/2)
        guard let cg = image.cgImage?.cropping(to: CGRect(origin: origin, size: CGSize(width: side, height: side))) else { return }
        let square = UIImage(cgImage: cg); let renderer = UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512))
        avatarData = renderer.image { _ in square.draw(in: CGRect(x: 0, y: 0, width: 512, height: 512)) }.jpegData(compressionQuality: 0.85)
    }

    private func languageCode(_ value: String) -> String { languages.first(where: { $0.0.caseInsensitiveCompare(value) == .orderedSame || $0.1 == value.lowercased() })?.1 ?? "en" }
    private func canonicalLevel(_ value: String) -> String {
        if let canonical = levels.first(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) {
            return canonical
        }
        for language in languages.map(\.1) {
            if let canonical = levels.first(where: {
                levelLabel($0, languageCode: language).caseInsensitiveCompare(value) == .orderedSame
            }) {
                return canonical
            }
        }
        return "Beginner"
    }

    private func levelLabel(_ canonical: String, languageCode: String) -> String {
        let translations: [String: [String: String]] = [
            "en": ["Beginner": "Beginner", "Intermediate": "Intermediate", "Advanced": "Advanced", "Expert": "Expert"],
            "es": ["Beginner": "Principiante", "Intermediate": "Intermedio", "Advanced": "Avanzado", "Expert": "Experto"],
            "fr": ["Beginner": "Débutant", "Intermediate": "Intermédiaire", "Advanced": "Avancé", "Expert": "Expert"],
            "pt": ["Beginner": "Iniciante", "Intermediate": "Intermediário", "Advanced": "Avançado", "Expert": "Especialista"],
            "ar": ["Beginner": "مبتدئ", "Intermediate": "متوسط", "Advanced": "متقدم", "Expert": "خبير"],
            "so": ["Beginner": "Bilow", "Intermediate": "Dhexdhexaad", "Advanced": "Sare", "Expert": "Khabiir"],
            "ne": ["Beginner": "शुरुआती", "Intermediate": "मध्यम", "Advanced": "उन्नत", "Expert": "विशेषज्ञ"],
            "hi": ["Beginner": "शुरुआती", "Intermediate": "मध्यम", "Advanced": "उन्नत", "Expert": "विशेषज्ञ"]
        ]
        return translations[languageCode]?[canonical] ?? translations["en"]?[canonical] ?? canonical
    }
}

enum ProfileBirthDateCodec {
    static func date(from value: String) -> Date? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.count >= 10 {
            let dateOnly = DateFormatter()
            dateOnly.calendar = Calendar(identifier: .gregorian)
            dateOnly.locale = Locale(identifier: "en_US_POSIX")
            dateOnly.timeZone = .current
            dateOnly.dateFormat = "yyyy-MM-dd"
            if let date = dateOnly.date(from: String(trimmed.prefix(10))) { return date }
        }

        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: trimmed) { return date }

        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        if let date = standard.date(from: trimmed) { return date }

        return nil
    }

    static func string(from date: Date) -> String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02dT00:00:00.000Z",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }

    static func birthYear(from date: Date) -> String {
        String(Calendar.current.component(.year, from: date))
    }

    static func age(from birthDate: Date, now: Date = Date()) -> String {
        String(max(0, Calendar.current.dateComponents([.year], from: birthDate, to: now).year ?? 0))
    }
}
