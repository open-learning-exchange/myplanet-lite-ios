import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension RegisterWizardView {
    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Image("AppLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 72, height: 72)
                    .padding(.top, 12)

                Text("register_intro")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(Color("darkOle"))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                if step == 1 {
                    usernameStep
                } else if step == 2 {
                    nameStep
                } else if step == 3 {
                    birthDateStep
                } else if step == 4 {
                    genderStep
                } else if step == 5 {
                    contactStep
                } else if step == 6 {
                    passwordStep
                } else if step == 7 {
                    languageLevelStep
                } else {
                    licenseStep
                }

                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .padding(.top, 8)
            .safeAreaInset(edge: .bottom) {
                if step == 8 {
                    HStack(spacing: 12) {
                        Button("back") {
                            step = 7
                        }
                        .buttonStyle(.bordered)
                        .foregroundColor(Color("button_primary"))

                        Button("accept") {
                            Task {
                                await registerUser()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color("button_primary"))
                        .foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)
                    .background(.clear)
                } else {
                    Button("register_next") {
                        handleNext()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color("button_primary"))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)
                    .background(.clear)
                    .disabled(isNextDisabled)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            Text("back")
                        }
                    }
                }
            }
        }
        .alert("connection_invalid", isPresented: $showRegistrationError) {
            Button("OK", role: .cancel) {}
        }
    }
    var usernameStep: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("register_choose_username")
                .font(.headline)
                .foregroundColor(Color("darkOle"))

            Text("register_username_rules")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Color("darkOle").opacity(0.8))

            TextField("username", text: $username)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onChange(of: username) { _, newValue in
                    let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    let withoutSpaces = trimmed.replacingOccurrences(of: " ", with: "")
                    if withoutSpaces != newValue {
                        username = withoutSpaces
                    }
                    showUsernameTakenInline = false
                }

            if showUsernameTakenInline {
                Text("user_taken_message")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.red)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
    }
    var nameStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("register_name_prompt")
                .font(.headline)
                .foregroundColor(Color("darkOle"))

            Text("register_name_helper")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Color("darkOle").opacity(0.8))

            VStack(spacing: 10) {
                TextField("first_name", text: $firstName)
                    .textFieldStyle(.roundedBorder)

                TextField("middle_name", text: $middleName)
                    .textFieldStyle(.roundedBorder)

                TextField("last_name", text: $lastName)
                    .textFieldStyle(.roundedBorder)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
    }
    var birthDateStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("register_birth_prompt")
                .font(.headline)
                .foregroundColor(Color("darkOle"))

            Text("register_birth_helper")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Color("darkOle").opacity(0.8))

            DatePicker(
                "date_of_birth",
                selection: $birthDate,
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .onChange(of: birthDate) { _, _ in
                hasBirthDate = true
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
    }
    var genderStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("register_gender_prompt")
                .font(.headline)
                .foregroundColor(Color("darkOle"))

            Text("register_gender_helper")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Color("darkOle").opacity(0.8))

            VStack(spacing: 12) {
                genderOption(title: "gender_female", value: "female")
                genderOption(title: "gender_male", value: "male")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
    }
    func genderOption(title: String, value: String) -> some View {
        Button {
            selectedGender = value
        } label: {
            HStack {
                Text(LocalizedStringKey(title))
                    .foregroundColor(Color("darkOle"))
                Spacer()
                Image(systemName: selectedGender == value ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(selectedGender == value ? Color("button_primary") : .gray)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        selectedGender == value ? Color("button_primary") : Color.gray.opacity(0.4),
                        lineWidth: 1
                    )
            )
        }
    }
    var contactStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("register_contact_prompt")
                .font(.headline)
                .foregroundColor(Color("darkOle"))

            Text("register_contact_helper")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Color("darkOle").opacity(0.8))

            VStack(spacing: 10) {
                TextField("email", text: $email)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.emailAddress)
                    .onChange(of: email) { _, newValue in
                        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                        let withoutSpaces = trimmed.replacingOccurrences(of: " ", with: "")
                        if withoutSpaces != newValue {
                            email = withoutSpaces
                        }
                    }

                TextField("phone_number", text: $phoneNumber)
                    .textFieldStyle(.roundedBorder)
                    .keyboardType(.numberPad)
                    .onChange(of: phoneNumber) { _, newValue in
                        let digits = newValue.filter { $0.isNumber }
                        if digits != newValue {
                            phoneNumber = digits
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
    }
    var passwordStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("register_password_prompt")
                .font(.headline)
                .foregroundColor(Color("darkOle"))

            Text("register_password_helper")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Color("darkOle").opacity(0.8))

            VStack(spacing: 10) {
                passwordField(
                    title: LocalizedStringKey("password"),
                    text: $password,
                    isVisible: $isPasswordVisible
                )

                passwordField(
                    title: LocalizedStringKey("confirm_password"),
                    text: $confirmPassword,
                    isVisible: $isConfirmPasswordVisible
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
    }
    func passwordField(
        title: LocalizedStringKey,
        text: Binding<String>,
        isVisible: Binding<Bool>
    ) -> some View {
        ZStack(alignment: .trailing) {
            Group {
                if isVisible.wrappedValue {
                    TextField(title, text: text)
                } else {
                    SecureField(title, text: text)
                }
            }
            .textFieldStyle(.roundedBorder)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.trailing, 36)

            Button {
                isVisible.wrappedValue.toggle()
            } label: {
                Image(systemName: isVisible.wrappedValue ? "eye.slash" : "eye")
                    .foregroundColor(.gray)
            }
            .padding(.trailing, 8)
            .accessibilityLabel(isVisible.wrappedValue ? "Hide Password" : "Show Password")
        }
    }
    var languageLevelStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("register_language_level_prompt")
                .font(.headline)
                .foregroundColor(Color("darkOle"))

            Text("register_language_level_helper")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Color("darkOle").opacity(0.8))

            VStack(alignment: .leading, spacing: 8) {
                Text("language_label")
                    .font(.subheadline)
                    .foregroundColor(Color("darkOle"))

                Picker("language_label", selection: $selectedLanguage) {
                    Text("select_option").tag("")
                    ForEach(availableLanguages, id: \.value) { option in
                        Text(option.displayName).tag(option.value)
                    }
                }
                .pickerStyle(.menu)
                .onChange(of: selectedLanguage) { _, _ in
                    selectedLevel = ""
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("level_label")
                    .font(.subheadline)
                    .foregroundColor(Color("darkOle"))

                Picker("level_label", selection: $selectedLevel) {
                    Text("select_option").tag("")
                    ForEach(availableLevels, id: \.value) { option in
                        Text(option.displayName).tag(option.value)
                    }
                }
                .pickerStyle(.menu)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
    }
    var licenseStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("register_license_prompt")
                .font(.headline)
                .foregroundColor(Color("darkOle"))

            Text("register_license_helper")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Color("darkOle").opacity(0.8))

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("eula_title")
                        .font(.title3)
                        .fontWeight(.bold)
                        .foregroundColor(Color("darkOle"))

                    Text("eula_subtitle")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(Color("darkOle").opacity(0.85))

                    eulaSection(title: "eula_section1_title", body: "eula_section1_body")
                    eulaSection(title: "eula_section2_title", body: "eula_section2_body")
                    eulaSection(title: "eula_section3_title", body: "eula_section3_body")
                    eulaSection(title: "eula_section4_title", body: "eula_section4_body")
                    eulaSection(title: "eula_section5_title", body: "eula_section5_body")
                    eulaSection(title: "eula_section6_title", body: "eula_section6_body")
                    eulaSection(title: "eula_section7_title", body: "eula_section7_body")
                    eulaSection(title: "eula_section8_title", body: "eula_section8_body")
                }
                .padding(16)
            }
            .background(Color("app_black").opacity(0.03))
            .cornerRadius(12)

            Button {
                useLoginAutofill.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: useLoginAutofill ? "checkmark.square" : "square")
                        .foregroundColor(.gray)
                    Text("license_autofill")
                        .foregroundColor(Color("darkOle"))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
    }
    @ViewBuilder
    func eulaSection(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(LocalizedStringKey(title))
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(Color("darkOle"))
            Text(LocalizedStringKey(body))
                .font(.footnote)
                .foregroundColor(Color("darkOle").opacity(0.85))
        }
    }
    var availableLanguages: [(displayName: String, value: String)] {
        [
            ("Español", "Spanish"),
            ("English", "English"),
            ("Français", "French"),
            ("हिन्दी", "Hindi"),
            ("नेपाली", "Nepali"),
            ("Português", "Portuguese"),
            ("العربية", "Arabic"),
            ("Soomaali", "Somali")
        ]
    }
    var availableLevels: [(displayName: String, value: String)] {
        levelOptionsByLanguage[selectedLanguage, default: levelOptionsByLanguage["English", default: []]]
    }
}
