import ImageIO
import PhotosUI
import SwiftUI

struct ProfileAvatar: View {
    let profile: Profile
    let size: CGFloat
    var body: some View { AvatarFace(photo: profile.photo.flatMap(ProfileStore.photo), avatar: profile.avatar, size: size) }
}

struct AvatarFace: View {
    /// Round in TA TV, a soft square in the films app.
    static func shape(_ size: CGFloat) -> RoundedRectangle { RoundedRectangle(cornerRadius: Brand.cinema ? size * 0.24 : size / 2, style: .continuous) }
    let photo: UIImage?
    let avatar: Int
    let size: CGFloat
    var body: some View {
        Group {
            if let photo { Image(uiImage: photo).renderingMode(.original).resizable().scaledToFill() } else {
                let face = Avatar.all.indices.contains(avatar) ? Avatar.all[avatar] : Avatar.all[0]
                LinearGradient(colors: [face.top, face.bottom], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay { Image(systemName: face.symbol).resizable().scaledToFit().foregroundStyle(.white).frame(width: size * 0.46, height: size * 0.46).shadow(color: .black.opacity(0.3), radius: size * 0.04, y: size * 0.02) }
            }
        }
        .frame(width: size, height: size).clipShape(Self.shape(size))
        .overlay(Self.shape(size).strokeBorder(.white.opacity(Brand.cinema ? 0.12 : 0.25), lineWidth: max(1, size / 90)))
        .accessibilityHidden(true)
    }
}

/// "Who's watching?"
struct ProfilesView: View {
    @Environment(AppModel.self) private var app
    @State private var managing = false
    @State private var editing: Profile?
    @State private var adding = false

    var body: some View {
        ScrollView {
            VStack(spacing: 34) {
                VStack(spacing: 10) {
                    Image("Mark").resizable().scaledToFit().frame(height: 84).shadow(color: TA.indigo, radius: 30).accessibilityHidden(true)
                    Text(managing ? L("إدارة البروفايلات", "Manage profiles") : L("من يشاهد؟", "Who's watching?")).font(.ta(.largeTitle, .bold)).accessibilityAddTraits(.isHeader)
                }
                GlassGroup(spacing: 10) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 138, maximum: 190), spacing: 18)], spacing: 18) {
                        ForEach(app.profiles) { card($0) }
                        if app.profiles.count < 8 {
                            Button { adding = true } label: {
                                tile(L("بروفايل جديد", "New profile")) { Image(systemName: "plus").font(.system(size: 40, weight: .light)).foregroundStyle(TA.accent).frame(width: 96, height: 96) }
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                }
                Button { withAnimation(.smooth) { managing.toggle() } } label: {
                    Label(managing ? L("تم", "Done") : L("إدارة", "Manage"), systemImage: managing ? "checkmark" : "pencil").font(.ta(.subheadline, .semibold))
                        .padding(.horizontal, 22).frame(minHeight: 48).glass(Capsule(), interactive: true).contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(24).padding(.top, 30).frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .foregroundStyle(TA.text).screenBackground()
        .sheet(item: $editing) { ProfileEditor(profile: $0, isNew: false) }
        .sheet(isPresented: $adding) { ProfileEditor(profile: Profile(name: "", avatar: app.profiles.count % Avatar.all.count), isNew: true) }
    }

    private func card(_ profile: Profile) -> some View {
        Button {
            Task { if managing { if await app.mayEdit(profile) { editing = profile } } else { await app.select(profile) } }
        } label: {
            tile(profile.name) {
                ProfileAvatar(profile: profile, size: 96)
                    .overlay(alignment: .bottomTrailing) {
                        if managing || profile.locked {
                            Image(systemName: managing ? "pencil" : "lock.fill").font(.ta(.footnote, .bold)).frame(width: 32, height: 32).glass(Circle(), tint: managing ? TA.accent : nil)
                                .foregroundStyle(managing ? TA.accentInk : TA.text)
                        }
                    }
            }
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(profile.locked ? L("\(profile.name)، مقفل", "\(profile.name), locked") : profile.name)
    }
    private func tile(_ title: String, @ViewBuilder _ face: () -> some View) -> some View {
        VStack(spacing: 12) {
            face()
            Text(title).font(.ta(.headline)).lineLimit(1)
        }
        .padding(.vertical, 20).padding(.horizontal, 12).frame(maxWidth: .infinity)
        .glass(RoundedRectangle(cornerRadius: 32, style: .continuous), interactive: true)
        .contentShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
    }
}

struct ProfileEditor: View {
    @State var profile: Profile
    let isNew: Bool
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var picked: PhotosPickerItem?
    @State private var photo: UIImage?
    @State private var photoChanged = false
    @State private var cropping: CropTarget?
    @State private var problem: String?
    @State private var deleting = false
    private struct CropTarget: Identifiable { let id = UUID(); let image: UIImage }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        VStack(spacing: 16) {
                            AvatarFace(photo: photo, avatar: profile.avatar, size: 128)
                            HStack(spacing: 10) {
                                PhotosPicker(selection: $picked, matching: .images) {
                                    Label(L("صورة من الاستوديو", "Choose a photo"), systemImage: "photo.on.rectangle.angled").font(.ta(.subheadline, .semibold))
                                        .padding(.horizontal, 18).frame(minHeight: 46).glass(Capsule(), interactive: true).contentShape(Capsule())
                                }
                                if photo != nil {
                                    Button { photo = nil; photoChanged = true } label: { Image(systemName: "trash").frame(width: 46, height: 46).glass(Circle(), interactive: true).contentShape(Circle()) }
                                        .accessibilityLabel(L("إزالة الصورة", "Remove photo"))
                                }
                            }
                            .buttonStyle(.plain)
                            if let problem { Text(problem).font(.ta(.footnote)).foregroundStyle(TA.live) }
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    Section { TextField(L("اسم البروفايل", "Profile name"), text: $profile.name) } header: { FormHead(L("الاسم", "Name")) }
                    Section {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 12)], spacing: 12) {
                            ForEach(Avatar.all.indices, id: \.self) { i in
                                let on = photo == nil && profile.avatar == i
                                Button { profile.avatar = i; if photo != nil { photo = nil; photoChanged = true } } label: {
                                    AvatarFace(photo: nil, avatar: i, size: 50).padding(3).overlay(AvatarFace.shape(56).strokeBorder(on ? TA.accent : .clear, lineWidth: 3))
                                }
                                .buttonStyle(PressStyle()).accessibilityLabel(L("رمز \(i + 1)", "Avatar \(i + 1)")).accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 6)
                    } header: { FormHead(L("أو اختر رمزًا", "Or pick an avatar")) }
                    Section {
                        Picker(L("الثيم", "Theme"), selection: Binding(get: { profile.theme ?? ThemeStore.shared.current.id }, set: { profile.theme = $0 })) {
                            ForEach(Theme.all) { Text($0.name).tag($0.id) }
                        }
                        Toggle(L("قفل البروفايل بـ Face ID", "Lock with Face ID"), isOn: Binding(get: { profile.locked }, set: { on in
                            if on, !AppLock.available { problem = L("فعّل رمز دخول للجهاز من إعدادات الآيفون أولًا.", "Set a device passcode in iPhone Settings first.") } else { profile.locked = on }
                        }))
                    } footer: {
                        Text(isNew ? L("المفضلة وسجل المشاهدة لكل بروفايل لحاله. الأقسام المخفية في بروفايلاتك الحالية تبقى مخفية هنا أيضًا.", "Favourites and history are separate for each profile. Sections hidden in your current profiles stay hidden here too.")
                             : L("لو عندك أطفال، اقفل بروفايلك حتى ما يفتحونه.", "If children use this phone, lock your profile so they can't open it.")).font(.ta(.footnote))
                    }
                    if !isNew, app.profiles.count > 1 {
                        Section { Button(L("حذف البروفايل", "Delete profile"), role: .destructive) { deleting = true } }
                    }
                }
                .listRowBackground(TA.row)
            }
            .glassForm()
            .navigationTitle(isNew ? L("بروفايل جديد", "New profile") : L("تعديل البروفايل", "Edit profile")).toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("حفظ", "Save"), action: save).disabled(profile.name.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
            .confirmationDialog(L("حذف هذا البروفايل؟", "Delete this profile?"), isPresented: $deleting, titleVisibility: .visible) {
                Button(L("حذف \(profile.name)", "Delete \(profile.name)"), role: .destructive) { app.delete(profile); dismiss() }
            } message: { Text(L("تُحذف مفضلته وسجل مشاهدته نهائيًا.", "Its favourites and history are deleted for good.")) }
        }
        .foregroundStyle(TA.text)
        .glassSheet()
        .onAppear { if !photoChanged { photo = profile.photo.flatMap(ProfileStore.photo) } }
        .onChange(of: picked) {
            guard let picked else { return }
            self.picked = nil
            Task {
                problem = nil
                guard let data = try? await picked.loadTransferable(type: Data.self), let image = await Task.detached(operation: { shrink(data) }).value else {
                    problem = L("تعذّر فتح هذه الصورة. جرّب صورة ثانية.", "That photo couldn't be opened. Try another one.")
                    return
                }
                cropping = CropTarget(image: image)
            }
        }
        .sheet(item: $cropping) { target in PhotoCropper(image: target.image) { photo = $0; photoChanged = true } }
    }

    private func save() {
        profile.name = String(profile.name.trimmingCharacters(in: .whitespaces).prefix(24))
        if photoChanged {
            let old = profile.photo
            if let photo {
                guard let name = ProfileStore.savePhoto(photo) else { problem = L("تعذّر حفظ الصورة. تأكد من مساحة الجهاز.", "The photo couldn't be saved. Check your free space."); return }
                profile.photo = name
            } else { profile.photo = nil }
            ProfileStore.deletePhoto(old)
        }
        app.store(profile)
        dismiss()
    }
}

private func shrink(_ data: Data) -> UIImage? {
    let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1600]
    return CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary) }.map { UIImage(cgImage: $0) }
}

/// Move and zoom a photo inside a circle.
struct PhotoCropper: View {
    let image: UIImage
    let done: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var zoom = 1.0
    @State private var offset = CGSize.zero
    @GestureState private var pinch = 1.0
    @GestureState private var drag = CGSize.zero
    private let side: CGFloat = 300

    private func fitted(_ z: Double) -> CGSize {
        let k = side / min(image.size.width, image.size.height) * z
        return CGSize(width: image.size.width * k, height: image.size.height * k)
    }
    private func limit(_ z: Double) -> Double { min(max(z, 1), 5) }
    /// The circle must never show an empty edge.
    private func limit(_ o: CGSize, _ z: Double) -> CGSize {
        let size = fitted(z), x = (size.width - side) / 2, y = (size.height - side) / 2
        return CGSize(width: min(max(o.width, -x), x), height: min(max(o.height, -y), y))
    }

    var body: some View {
        let z = limit(zoom * pinch)
        let o = limit(CGSize(width: offset.width + drag.width, height: offset.height + drag.height), z)
        NavigationStack {
            VStack(spacing: 24) {
                Color.black.frame(width: side, height: side)
                    .overlay { Image(uiImage: image).resizable().frame(width: fitted(z).width, height: fitted(z).height).offset(o) }
                    .clipShape(Circle()).overlay(Circle().strokeBorder(.white.opacity(0.6), lineWidth: 2)).contentShape(Circle())
                    .gesture(DragGesture().updating($drag) { v, s, _ in s = v.translation }.onEnded { v in
                        offset = limit(CGSize(width: offset.width + v.translation.width, height: offset.height + v.translation.height), zoom)
                    }.simultaneously(with: MagnifyGesture().updating($pinch) { v, s, _ in s = v.magnification }.onEnded { v in
                        zoom = limit(zoom * v.magnification)
                        offset = limit(offset, zoom)
                    }))
                    .environment(\.layoutDirection, .leftToRight)
                    .accessibilityLabel(L("معاينة الصورة", "Photo preview"))
                Slider(value: Binding(get: { zoom }, set: { zoom = $0; offset = limit(offset, $0) }), in: 1...5) { Text(L("التكبير", "Zoom")) } minimumValueLabel: { Image(systemName: "photo").font(.footnote) } maximumValueLabel: { Image(systemName: "photo").font(.ta(.title2)) }
                    .tint(TA.accent).padding(.horizontal, 20).frame(height: 56).glass(Capsule(), interactive: true).frame(maxWidth: 340)
                Text(L("حرّك الصورة وكبّرها حتى تناسب الدائرة", "Move and zoom until it fits the circle")).font(.ta(.subheadline)).foregroundStyle(TA.muted)
            }
            .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(L("قص الصورة", "Crop photo")).toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("استخدام", "Use")) { done(render()); dismiss() } }
            }
        }
        .foregroundStyle(TA.text).glassSheet().interactiveDismissDisabled()
    }
    private func render() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let out: CGFloat = 512, k = out / side, size = fitted(zoom)
        return UIGraphicsImageRenderer(size: CGSize(width: out, height: out), format: format).image { _ in
            image.draw(in: CGRect(x: (side / 2 + offset.width - size.width / 2) * k, y: (side / 2 + offset.height - size.height / 2) * k, width: size.width * k, height: size.height * k))
        }
    }
}
