import SwiftUI

struct LoginView: View {
    /// True when shown from settings to add another account.
    var adding = false
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var name = ""
    @State private var showPassword = false
    @State private var busy = false
    @State private var problem: String?
    @FocusState private var focus: Field?
    private enum Field { case address, username, password, name }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Image("Mark").resizable().scaledToFit().frame(height: adding ? 110 : 160)
                    .shadow(color: TA.indigo.opacity(0.9), radius: 40)
                    .accessibilityHidden(true)
                Text(verbatim: Brand.name).font(.ta(.largeTitle, .bold)).padding(.top, 14)
                Text(L("أدخل بيانات اشتراكك وابدأ المشاهدة", "Enter your subscription details to start watching"))
                    .font(.ta(.subheadline)).foregroundStyle(TA.muted).multilineTextAlignment(.center).padding(.bottom, 28)

                VStack(spacing: 0) {
                    field("server.rack", L("السيرفر", "Server")) {
                        TextField("", text: $address, prompt: Text(verbatim: "http://example.com:8080"))
                            .keyboardType(.URL).textContentType(.URL).focused($focus, equals: .address)
                    }
                    Divider().overlay(TA.line)
                    field("person", L("المستخدم", "Username")) {
                        TextField("", text: $username).textContentType(.username).focused($focus, equals: .username)
                    }
                    Divider().overlay(TA.line)
                    field("lock", L("كلمة المرور", "Password")) {
                        Group {
                            if showPassword { TextField("", text: $password) } else { SecureField("", text: $password) }
                        }
                        .textContentType(.password).focused($focus, equals: .password)
                        Button { showPassword.toggle() } label: {
                            Image(systemName: showPassword ? "eye.slash" : "eye").foregroundStyle(TA.muted).frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(showPassword ? L("إخفاء كلمة المرور", "Hide password") : L("إظهار كلمة المرور", "Show password"))
                    }
                    Divider().overlay(TA.line)
                    field("tag", L("اسم الحساب", "Label")) {
                        TextField("", text: $name, prompt: Text(L("اختياري", "Optional"))).focused($focus, equals: .name)
                    }
                }
                .glass(RoundedRectangle(cornerRadius: 26, style: .continuous))

                if let problem {
                    Label(problem, systemImage: "exclamationmark.circle.fill").font(.ta(.subheadline)).foregroundStyle(TA.live)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14).padding(.horizontal, 6)
                }
                GlassGroup {
                    VStack(spacing: 12) {
                        Button(action: submit) { PrimaryLabel(title: busy ? L("جارٍ الدخول…", "Signing in…") : L("دخول", "Sign in"), icon: "play.fill", busy: busy) }
                            .buttonStyle(.plain).disabled(busy || address.isEmpty)
                            .opacity(address.isEmpty ? 0.55 : 1)
                        Button(action: paste) {
                            Label(L("لصق رابط الاشتراك كاملًا", "Paste the full playlist link"), systemImage: "doc.on.clipboard")
                                .font(.ta(.subheadline, .semibold)).foregroundStyle(TA.text)
                                .frame(maxWidth: .infinity, minHeight: 50).glass(Capsule(), interactive: true).contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 18)
                Text(L("بياناتك تُحفظ داخل جهازك، ولا تُرسل إلا إلى سيرفر اشتراكك.", "Your details stay on this device and are sent only to your provider's server."))
                    .font(.ta(.footnote)).foregroundStyle(TA.muted).multilineTextAlignment(.center).padding(.top, 20)
            }
            .padding(.horizontal, 22).padding(.top, adding ? 24 : 50).padding(.bottom, 40)
            .frame(maxWidth: 480).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .foregroundStyle(TA.text)
        .screenBackground()
        .onSubmit {
            switch focus {
            case .address: focus = .username
            case .username: focus = .password
            default: submit()
            }
        }
    }

    private func field(_ icon: String, _ title: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(TA.accent).frame(width: 24)
            Text(title).font(.ta(.subheadline)).foregroundStyle(TA.muted).frame(width: 92, alignment: .leading)
            HStack(spacing: 0) { content() }
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .environment(\.layoutDirection, .leftToRight)
                .accessibilityLabel(title)
        }
        .padding(.horizontal, 16).frame(minHeight: 56)
    }

    private func paste() {
        guard let text = UIPasteboard.general.string, let parsed = XtreamClient.parse(address: text) else {
            problem = L("ما لقيت رابط اشتراك في الحافظة.", "There's no playlist link on the clipboard.")
            return
        }
        problem = nil
        address = parsed.base
        if let u = parsed.username { username = u }
        if let p = parsed.password { password = p }
    }

    private func submit() {
        guard !busy, !address.isEmpty else { return }
        busy = true
        problem = nil
        focus = nil
        Task {
            do {
                try await app.signIn(name: name, address: address, username: username.trimmingCharacters(in: .whitespaces), password: password.trimmingCharacters(in: .whitespaces))
                if adding { dismiss() }
            } catch { problem = message(for: error) }
            busy = false
        }
    }
}
