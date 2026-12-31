import Foundation
import Combine

@MainActor
final class SessionStore: ObservableObject {
    @Published var token: String?
    @Published var profile: Profile?
    @Published var lastError: String?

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
        do {
            let value = try await api.signIn(login: login, password: password)
            TokenStore.write(value)
            token = value
            await loadProfile()
        } catch {
            lastError = error.localizedDescription
        }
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
