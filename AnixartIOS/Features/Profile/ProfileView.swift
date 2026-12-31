import SwiftUI

struct ProfileView: View {
    @EnvironmentObject private var session: SessionStore

    @State private var login = ""
    @State private var password = ""
    @State private var isSubmitting = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if session.token == nil {
                    signInForm
                } else {
                    profileContent
                }
            }
            .padding(16)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Профиль")
        .navigationBarTitleDisplayMode(.large)
        .task {
            if session.token != nil, session.profile == nil {
                await session.loadProfile()
            }
        }
    }

    private var signInForm: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.crop.circle")
                .font(.system(size: 56))
                .foregroundStyle(Theme.textTertiary)
                .padding(.top, 24)
            Text("Вход в Anixart")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Theme.text)
            TextField("Логин или почта", text: $login)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(12)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .foregroundStyle(Theme.text)
            SecureField("Пароль", text: $password)
                .textContentType(.password)
                .padding(12)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .foregroundStyle(Theme.text)
            if let error = session.lastError {
                Text(error)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button {
                Task {
                    isSubmitting = true
                    await session.signIn(login: login.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
                    isSubmitting = false
                    if session.token != nil { password = "" }
                }
            } label: {
                HStack {
                    if isSubmitting { ProgressView().tint(.white) }
                    Text(isSubmitting ? "Вход…" : "Войти")
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .disabled(isSubmitting || login.isEmpty || password.isEmpty)
            .opacity((isSubmitting || login.isEmpty || password.isEmpty) ? 0.5 : 1)
        }
    }

    private var profileContent: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                Group {
                    if let url = session.profile?.avatarURL {
                        AsyncImage(url: url) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Image(systemName: "person.fill").foregroundStyle(Theme.textTertiary)
                        }
                    } else {
                        Image(systemName: "person.fill").foregroundStyle(Theme.textTertiary)
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(Circle())
                .background(Theme.surfaceHigh)

                VStack(alignment: .leading, spacing: 4) {
                    Text(session.profile?.displayName ?? "Аккаунт Anixart")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Theme.text)
                    if let login = session.profile?.login {
                        Text("@\(login)")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    if let id = session.profile?.id {
                        Text("ID: \(id)")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                Spacer()
            }
            .padding(14)
            .cardBackground()

            if session.profile == nil {
                ProgressView().tint(Theme.accent)
            }

            if let error = session.lastError {
                Text(error)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.accent)
            }

            Button {
                Task { await session.loadProfile() }
            } label: {
                Text("Обновить профиль")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            Button {
                session.signOut()
            } label: {
                Text("Выйти")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }
}
