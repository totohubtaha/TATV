import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @AppStorage("language") private var language = AppLanguage.current.rawValue
    @AppStorage("preferVLC") private var preferVLC = false
    @AppStorage("autoPiP") private var autoPiP = true
    @AppStorage("autoNext") private var autoNext = true
    @AppStorage("autoTwin") private var autoTwin = true
    @State private var adding = false
    @Environment(AppLock.self) private var lock
    @State private var lockProblem = false
    @State private var removing: Account?
    @State private var refreshing = false
    @State private var clearing = false
    @State private var editing: Profile?

    var body: some View {
        NavigationStack {
            Form {
                Group {
                Section {
                    Button { editing = app.profile } label: {
                        HStack(spacing: 14) {
                            ProfileAvatar(profile: app.profile, size: 58)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.profile.name).font(.ta(.title3, .bold)).foregroundStyle(TA.text)
                                Text(L("الاسم والصورة والثيم والقفل", "Name, photo, theme and lock")).font(.ta(.footnote)).foregroundStyle(TA.muted)
                            }
                            Spacer()
                            Image(systemName: "pencil").foregroundStyle(TA.accent)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Button(L("تبديل البروفايل أو إضافة جديد", "Switch or add a profile"), systemImage: "person.2.crop.square.stack") { dismiss(); app.beforeSwitch?(); app.choosing = true }
                }
                if let info = app.info {
                    Section {
                        LabeledContent(L("الحالة", "Status"), value: info.isActive ? L("فعّال", "Active") : info.status)
                        LabeledContent(L("ينتهي في", "Expires")) {
                            if let date = info.expires { Text(date, format: .dateTime.day().month().year()) } else { Text(L("بدون تاريخ", "No date")) }
                        }
                        if info.maxConnections > 0 { LabeledContent(L("الاتصالات", "Connections"), value: "\(info.activeConnections) / \(info.maxConnections)") }
                    } header: { FormHead(L("الاشتراك", "Subscription")) }
                }
                Section {
                    NavigationLink { ThemePicker() } label: {
                        LabeledContent { Text(ThemeStore.shared.current.name) } label: { Label(L("المظهر والثيمات", "Appearance and themes"), systemImage: "paintpalette.fill") }
                    }
                    NavigationLink { IconPicker() } label: { Label(L("أيقونة التطبيق", "App icon"), systemImage: "app.gift.fill") }
                    NavigationLink { WidgetsPage() } label: { Label(L("الويدجت", "Widgets"), systemImage: "square.grid.2x2.fill") }
                }
                Section {
                    ForEach(app.accounts) { account in
                        Button { if account.id != app.current?.id { app.activate(account); dismiss() } } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(account.name).foregroundStyle(TA.text)
                                    Text(account.username).font(.ta(.caption)).foregroundStyle(TA.muted)
                                }
                                Spacer()
                                if account.id == app.current?.id { Image(systemName: "checkmark").foregroundStyle(TA.accent) }
                            }
                        }
                        .swipeActions { Button(L("حذف", "Delete"), role: .destructive) { removing = account } }
                        .contextMenu { Button(L("حذف الحساب", "Delete account"), systemImage: "trash", role: .destructive) { removing = account } }
                    }
                    Button(L("إضافة حساب", "Add account"), systemImage: "plus") { adding = true }
                } header: { FormHead(L("الحسابات", "Accounts")) }
                Section {
                    Toggle(L("نافذة عائمة عند الخروج (PiP)", "Picture in Picture when leaving"), isOn: $autoPiP)
                    Toggle(L("تشغيل الحلقة التالية تلقائيًا", "Play the next episode automatically"), isOn: $autoNext)
                    Toggle(L("بدّل القناة تلقائيًا إذا علّقت", "Switch channel automatically when one is down"), isOn: $autoTwin)
                    Toggle(L("استخدم محرك VLC دائمًا", "Always use the VLC engine"), isOn: $preferVLC)
                } header: { FormHead(L("المشغل", "Player")) } footer: {
                    Text(L("المحرك يُختار تلقائيًا. فعّل VLC فقط إذا واجهت مشاكل في التشغيل.", "The engine is chosen automatically. Turn on VLC only if you have playback problems.")).font(.ta(.footnote)) }
                Section {
                    Toggle(L("قفل التطبيق بـ Face ID", "Lock with Face ID"), isOn: Binding(get: { lock.enabled }, set: { on in
                        Task {
                            if !AppLock.available { lockProblem = true; if !on { lock.enabled = false }; return }
                            if await AppLock.confirm(on ? L("لتفعيل القفل", "Turn on the lock") : L("لإيقاف القفل", "Turn off the lock")) { lock.enabled = on }
                        }
                    }))
                    NavigationLink(L("الأقسام المخفية", "Hidden sections")) { HiddenSectionsView() }
                } header: { FormHead(L("الخصوصية والأطفال", "Privacy and children")) } footer: {
                    Text(lockProblem ? L("فعّل رمز دخول للجهاز من إعدادات الآيفون أولًا.", "Set a device passcode in iPhone Settings first.")
                         : L("الأقسام المخفية تختفي من القوائم والبحث، وتعديلها يحتاج Face ID أو رمز الجهاز.", "Hidden sections disappear from lists and search. Changing them needs Face ID or your passcode.")).font(.ta(.footnote)) }
                Section {
                    Picker(L("اللغة", "Language"), selection: $language) { ForEach(AppLanguage.allCases) { Text($0.label).tag($0.rawValue) } }
                    Button {
                        refreshing = true
                        Task { await app.refresh(); refreshing = false }
                    } label: { HStack { Text(L("تحديث القوائم الآن", "Refresh lists now")); Spacer(); if refreshing { ProgressView() } } }.disabled(refreshing)
                    Button(L("مسح سجل المشاهدة", "Clear watch history"), role: .destructive) { clearing = true }.disabled(app.user.history.isEmpty)
                }
                Section {
                    LabeledContent(L("الإصدار", "Version"), value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    Link(destination: URL(string: "https://taplus.app")!) { Text(verbatim: "taplus.app") }
                } footer: {
                    Text(L("TA TV مشغل فقط ولا يوفّر أي محتوى. يستخدم VLCKit من VideoLAN برخصة LGPL 2.1.", "TA TV is a player and provides no content. It uses VLCKit by VideoLAN under LGPL 2.1.")).font(.ta(.footnote)) }
                }
                .listRowBackground(TA.row)
            }
            .glassForm()
            .navigationTitle(L("الإعدادات", "Settings")).toolbarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("تم", "Done")) { dismiss() } } }
            .sheet(isPresented: $adding) { LoginView(adding: true).readingDirection() }
            .sheet(item: $editing) { ProfileEditor(profile: $0, isNew: false) }
            .confirmationDialog(L("حذف هذا الحساب؟", "Delete this account?"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { account in
                Button(L("حذف \(account.name)", "Delete \(account.name)"), role: .destructive) { app.remove(account) }
            } message: { _ in Text(L("تُحذف معه المفضلة وسجل المشاهدة.", "Its favourites and watch history are deleted too.")) }
            .confirmationDialog(L("مسح سجل المشاهدة؟", "Clear watch history?"), isPresented: $clearing, titleVisibility: .visible) {
                Button(L("مسح", "Clear"), role: .destructive) { app.clearHistory() }
            }
        }
        .glassSheet()
    }
}
