import SwiftUI
import UIKit

struct ProfileView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var settings: SettingsStore

    private enum Mode {
        case signIn
        case signUp
    }

    @State private var mode: Mode = .signIn

    // Вход
    @State private var login = ""
    @State private var password = ""
    @State private var isSubmitting = false

    // Регистрация
    @State private var suLogin = ""
    @State private var suEmail = ""
    @State private var suPassword = ""
    @State private var suPassword2 = ""
    @State private var suConsent = false
    @State private var suLoginMessage = ""
    @State private var suLoginOk = false

    // Код из письма
    @State private var code = ""
    @State private var isVerifying = false

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                VStack(spacing: 16) {
                    if session.token != nil {
                        profileContent
                    } else if session.signUpTicket != nil {
                        verifyForm
                    } else if mode == .signUp {
                        signUpForm
                    } else {
                        signInForm
                    }
                }
                .padding(16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Профиль")
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task {
            if session.token != nil, session.profile == nil {
                await session.loadProfile()
            }
        }
    }

    // MARK: - Вход

    private var signInForm: some View {
        VStack(spacing: 14) {
            headerIcon
            Text("Вход в Aninami")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            GlassCard {
                VStack(spacing: 12) {
                    inputField("Логин или почта", text: $login, keyboard: .default)
                    secureField("Пароль", text: $password)
                }
            }
            errorText
            ProminentGlassButton(title: isSubmitting ? "Вход…" : "Войти", systemImage: "arrow.right.circle.fill") {
                Task {
                    isSubmitting = true
                    await session.signIn(login: login.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
                    isSubmitting = false
                    if session.token != nil { password = "" }
                }
            }
            .disabled(isSubmitting || login.isEmpty || password.isEmpty)
            .opacity((isSubmitting || login.isEmpty || password.isEmpty) ? 0.5 : 1)

            Button {
                session.lastError = nil
                session.cancelSignUp()
                suLoginMessage = ""
                mode = .signUp
            } label: {
                Text("Нет аккаунта? Зарегистрироваться")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(settings.theme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .glassSurface(cornerRadius: 16, interactive: true)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Регистрация

    private var signUpForm: some View {
        VStack(spacing: 14) {
            headerIcon
            Text("Регистрация")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    inputField("Никнейм (3-20 символов)", text: $suLogin, keyboard: .asciiCapable)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: suLogin) { _, value in
                            checkSuggestedLogin(value)
                        }
                    if !suLoginMessage.isEmpty {
                        Text(suLoginMessage)
                            .font(.system(size: 12))
                            .foregroundStyle(suLoginOk ? Color.green : settings.theme.accent)
                    }
                    inputField("Почта", text: $suEmail, keyboard: .emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    secureField("Пароль", text: $suPassword)
                    secureField("Пароль ещё раз", text: $suPassword2)

                    Button {
                        suConsent.toggle()
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: suConsent ? "checkmark.square.fill" : "square")
                                .font(.system(size: 18))
                                .foregroundStyle(suConsent ? settings.theme.accent : .white.opacity(0.5))
                            Text("Согласен на обработку данных")
                                .font(.system(size: 13))
                                .foregroundStyle(.white.opacity(0.8))
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            errorText
            ProminentGlassButton(title: isSubmitting ? "Отправляю…" : "Создать аккаунт", systemImage: "person.badge.plus") {
                Task { await submitSignUp() }
            }
            .disabled(isSubmitting)
            .opacity(isSubmitting ? 0.5 : 1)

            Button {
                session.lastError = nil
                mode = .signIn
            } label: {
                Text("Уже есть аккаунт? Войти")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(settings.theme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .glassSurface(cornerRadius: 16, interactive: true)
            }
            .buttonStyle(.plain)
        }
    }

    private func submitSignUp() async {
        let name = suLogin.trimmingCharacters(in: .whitespacesAndNewlines)
        let mail = suEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        session.lastError = nil
        if name.count < 3 || name.count > 20 {
            session.lastError = "Никнейм: от 3 до 20 символов."
            return
        }
        if !mail.contains("@") {
            session.lastError = "Укажи почту."
            return
        }
        if suPassword.isEmpty {
            session.lastError = "Укажи пароль."
            return
        }
        if suPassword != suPassword2 {
            session.lastError = "Пароли не совпадают."
            return
        }
        if !suConsent {
            session.lastError = "Нужно согласие на обработку данных."
            return
        }
        isSubmitting = true
        let started = await session.requestSignUp(login: name, email: mail, password: suPassword)
        isSubmitting = false
        if started {
            code = ""
            suPassword = ""
            suPassword2 = ""
        }
    }

    private func checkSuggestedLogin(_ value: String) {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        suLoginMessage = ""
        suLoginOk = false
        guard name.count >= 3, name.count <= 20 else { return }
        Task {
            guard let result = await session.checkLogin(name) else { return }
            guard suLogin.trimmingCharacters(in: .whitespacesAndNewlines) == name else { return }
            if result.available {
                suLoginOk = true
                suLoginMessage = "Никнейм свободен."
            } else {
                suLoginOk = false
                if result.suggested.isEmpty {
                    suLoginMessage = "Никнейм занят."
                } else {
                    suLoginMessage = "Никнейм занят. Свободные: " + result.suggested.joined(separator: ", ")
                }
            }
        }
    }

    // MARK: - Код из письма

    private var verifyForm: some View {
        let ticket = session.signUpTicket
        return VStack(spacing: 14) {
            headerIcon
            Text("Подтверждение почты")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Мы отправили код на \(ticket?.email ?? "почту")." + codeLengthText(ticket?.codeLength ?? 0))
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.85))
                    Text("Проверь почту, иногда письмо попадает в спам.")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.55))
                    inputField("Код из письма", text: $code, keyboard: .numberPad)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
            if let info = session.lastInfo {
                Text(info)
                    .font(.system(size: 13))
                    .foregroundStyle(.green)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            errorText
            ProminentGlassButton(title: isVerifying ? "Проверяю…" : "Подтвердить", systemImage: "checkmark.seal.fill") {
                Task {
                    isVerifying = true
                    await session.verifySignUp(code: code.trimmingCharacters(in: .whitespacesAndNewlines))
                    isVerifying = false
                    if session.token != nil {
                        login = ""
                        password = ""
                        mode = .signIn
                    }
                }
            }
            .disabled(isVerifying || code.isEmpty)
            .opacity((isVerifying || code.isEmpty) ? 0.5 : 1)

            Button {
                Task { await session.resendSignUpCode() }
            } label: {
                Text("Отправить код ещё раз")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(settings.theme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .glassSurface(cornerRadius: 16, interactive: true)
            }
            .buttonStyle(.plain)

            Button {
                session.cancelSignUp()
                mode = .signUp
            } label: {
                Text("Назад")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .glassSurface(cornerRadius: 16, interactive: true)
            }
            .buttonStyle(.plain)
        }
    }

    private func codeLengthText(_ length: Int) -> String {
        length > 0 ? " Код из \(length) символов." : ""
    }

    // MARK: - Общие поля

    private var headerIcon: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [settings.theme.accent, settings.theme.accent2],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 84, height: 84)
                .blur(radius: 0.5)
            Image(systemName: "person.fill")
                .font(.system(size: 34))
                .foregroundStyle(.white)
        }
        .padding(.top, 20)
    }

    @ViewBuilder
    private var errorText: some View {
        if let error = session.lastError {
            Text(error)
                .font(.system(size: 13))
                .foregroundStyle(settings.theme.accent)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func inputField(_ placeholder: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        TextField(placeholder, text: text)
            .keyboardType(keyboard)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(12)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .foregroundStyle(.white)
    }

    private func secureField(_ placeholder: String, text: Binding<String>) -> some View {
        SecureField(placeholder, text: text)
            .textContentType(.password)
            .padding(12)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .foregroundStyle(.white)
    }

    // MARK: - Профиль

    private var profileContent: some View {
        VStack(spacing: 14) {
            GlassCard(cornerRadius: CGFloat(settings.cardCorner)) {
                HStack(spacing: 14) {
                    Group {
                        if let url = session.profile?.avatarURL {
                            AsyncImage(url: url) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                Image(systemName: "person.fill").foregroundStyle(.white.opacity(0.5))
                            }
                        } else {
                            Image(systemName: "person.fill").foregroundStyle(.white.opacity(0.5))
                        }
                    }
                    .frame(width: 64, height: 64)
                    .clipShape(Circle())
                    .background(Color.white.opacity(0.08))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.profile?.displayName ?? "Аккаунт Aninami")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                        if let login = session.profile?.login {
                            Text("@\(login)")
                                .font(.system(size: 13))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                        if let id = session.profile?.id {
                            Text("ID: \(id)")
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.45))
                        }
                    }
                    Spacer()
                }
            }

            if session.profile == nil {
                ProgressView().tint(settings.theme.accent)
            }

            errorText

            Button {
                Task { await session.loadProfile() }
            } label: {
                Text("Обновить профиль")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(settings.theme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .glassSurface(cornerRadius: 16, interactive: true)
            }
            .buttonStyle(.plain)

            Button {
                session.signOut()
            } label: {
                Text("Выйти")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(settings.theme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .glassSurface(cornerRadius: 16, interactive: true)
            }
            .buttonStyle(.plain)
        }
    }
}
