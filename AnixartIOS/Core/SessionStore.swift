import Foundation
import Combine

/// Данные начатой регистрации: сервер ждёт код из письма вместе с hash.
struct SignUpTicket: Equatable {
    let login: String
    let email: String
    let password: String
    let hash: String
    let codeLength: Int
}

@MainActor
final class SessionStore: ObservableObject {
    @Published var token: String?
    @Published var profile: Profile?
    @Published var lastError: String?
    @Published var lastInfo: String?
    @Published var signUpTicket: SignUpTicket?

    private let api = AnixartAPI()
    private var observer: NSObjectProtocol?

    init() {
        token = TokenStore.read()
        observer = NotificationCenter.default.addObserver(
            forName: .anixartSessionExpired, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.clearSession()
            }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    var isSignedIn: Bool {
        token != nil
    }

    func signIn(login: String, password: String) async {
        lastError = nil
        lastInfo = nil
        do {
            let value = try await api.signIn(login: login, password: password)
            TokenStore.write(value)
            token = value
            await loadProfile()
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Регистрация

    /// Проверка ника: свободен ли и какие свободные варианты предлагает сервер.
    func checkLogin(_ login: String) async -> CheckLoginResult? {
        do {
            return try await api.checkLogin(login)
        } catch {
            return nil
        }
    }

    /// Отправляет запрос на регистрацию: сервер шлёт код на почту.
    @discardableResult
    func requestSignUp(login: String, email: String, password: String) async -> Bool {
        lastError = nil
        lastInfo = nil
        do {
            let result = try await api.signUp(login: login, email: email, password: password)
            signUpTicket = SignUpTicket(
                login: login, email: email, password: password,
                hash: result.hash, codeLength: result.codeLength
            )
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func verifySignUp(code: String) async {
        guard let ticket = signUpTicket else { return }
        lastError = nil
        lastInfo = nil
        do {
            let value = try await api.verify(
                login: ticket.login, email: ticket.email, password: ticket.password,
                hash: ticket.hash, code: code
            )
            TokenStore.write(value)
            token = value
            signUpTicket = nil
            await loadProfile()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func resendSignUpCode() async {
        guard let ticket = signUpTicket else { return }
        lastError = nil
        lastInfo = nil
        do {
            try await api.resendCode(
                login: ticket.login, email: ticket.email, password: ticket.password, hash: ticket.hash
            )
            lastInfo = "Код отправлен ещё раз."
        } catch {
            lastError = error.localizedDescription
        }
    }

    func cancelSignUp() {
        signUpTicket = nil
        lastError = nil
        lastInfo = nil
    }

    func loadProfile() async {
        guard let token else { return }
        do {
            let loaded = try await api.profileInfo(token: token)
            if self.token == token { profile = loaded }
        } catch {
            if self.token != nil { lastError = error.localizedDescription }
        }
    }

    func signOut() {
        TokenStore.delete()
        clearSession()
    }

    private func clearSession() {
        token = nil
        profile = nil
    }
}
