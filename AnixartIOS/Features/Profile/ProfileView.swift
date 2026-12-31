import SwiftUI

struct ProfileView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var settings: SettingsStore

    @State private var login = ""
    @State private var password = ""
    @State private var isSubmitting = false

    var body: some View {
        ZStack {
            ThemeBackground()
            ScrollView {
                VStack(spacing: 16) {
                    if session.token == nil {
                        signInForm
                    } else {
                        profileContent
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

    private var signInForm: some View {
        VStack(spacing: 14) {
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
            Text("Вход в Anixart")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            GlassCard {
                VStack(spacing: 12) {
                    TextField("Логин или почта", text: $login)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(.white)
                    SecureField("Пароль", text: $password)
                        .textContentType(.password)
                        .padding(12)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(.white)
                }
            }
            if let error = session.lastError {
                Text(error)
                    .font(.system(size: 13))
                    .foregroundStyle(settings.theme.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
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
        }
    }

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
                        Text(session.profile?.displayName ?? "Аккаунт Anixart")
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

            if let error = session.lastError {
                Text(error)
                    .font(.system(size: 13))
                    .foregroundStyle(settings.theme.accent)
            }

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
