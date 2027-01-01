import SwiftUI

/// Starts, follows and stops the recording of one channel.
struct RecordSheet: View {
    let channel: PlayItem
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var now: EPGEntry?
    @State private var choice = Choice.manual
    @State private var chosen = false
    private var recorder: Recorder { .shared }
    enum Choice: Hashable { case programme, hours(Int), manual }

    var body: some View {
        let mine = recorder.isRecording(channel)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    ChannelLogo(link: channel.artwork, size: 62)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(mine ? recorder.current?.title ?? channel.title : now?.title ?? channel.title).font(.ta(.title2, .bold)).lineLimit(2)
                        Text(mine ? L("الحجم حتى الآن \(size(recorder.bytes))", "\(size(recorder.bytes)) so far") : channel.title).font(.ta(.subheadline)).foregroundStyle(TA.muted).monospacedDigit()
                    }
                    Spacer(minLength: 0)
                    if mine {
                        HStack(spacing: 7) { Circle().fill(TA.live).frame(width: 9, height: 9); Text(clock(recorder.seconds)).font(.ta(.subheadline, .bold)).monospacedDigit() }
                            .padding(.horizontal, 13).frame(height: 38).background(TA.live.opacity(0.2), in: Capsule())
                    }
                }
                if let problem = recorder.problem { Text(problem).font(.ta(.subheadline)).foregroundStyle(TA.live) }
                if recorder.active != nil, !mine {
                    note(L("تسجيل ثاني شغال الآن: \(recorder.current?.title ?? ""). أوقفه أولًا حتى تسجّل هذه القناة.", "Another recording is running: \(recorder.current?.title ?? ""). Stop it to record this channel."))
                    main(L("إيقاف وحفظ التسجيل الأول", "Stop and save the first one"), "stop.fill") { recorder.stop() }
                } else {
                    FormHead(L("يوقف التسجيل", "Stops")).padding(.top, 4)
                    VStack(spacing: 0) {
                        if let now { option(.programme, L("نهاية البرنامج + 15 دقيقة", "When the programme ends + 15 min"), L("ينتهي \(now.end.formatted(date: .omitted, time: .shortened))", "Ends at \(now.end.formatted(date: .omitted, time: .shortened))"), mine) }
                        option(.hours(1), L("بعد ساعة", "In 1 hour"), nil, mine)
                        option(.hours(2), L("بعد ساعتين", "In 2 hours"), nil, mine)
                        option(.hours(3), L("بعد 3 ساعات", "In 3 hours"), nil, mine)
                        option(.manual, L("أوقفه بنفسي", "I'll stop it"), L("يستمر لحد ما تضغط إيقاف", "Keeps going until you press stop"), mine, last: true)
                    }
                    .background(TA.row, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L("المساحة الفارغة بالجهاز", "Free space")).font(.ta(.callout, .semibold))
                            Text(L("تكفي تقريبًا \(hours) ساعة تسجيل", "About \(hours) hours of recording")).font(.ta(.caption)).foregroundStyle(TA.muted)
                        }
                        Spacer()
                        Text(size(Recorder.freeSpace)).font(.ta(.headline)).monospacedDigit()
                    }
                    .padding(16).background(TA.row, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    if mine {
                        main(L("إيقاف وحفظ", "Stop and save"), "stop.fill") { recorder.stop(); dismiss() }
                    } else {
                        main(L("ابدأ التسجيل", "Start recording"), "record.circle") { recorder.start(channel, title: now?.title ?? channel.title, until: end(choice)); if recorder.problem == nil { dismiss() } }
                    }
                    note(L("يستمر التسجيل إذا طلعت من التطبيق أو قفلت الشاشة، ويوقف إذا سكّرت التطبيق نهائيًا.", "Recording goes on when you leave the app or lock the screen. It stops if you close the app completely."))
                    if app.info?.maxConnections == 1 {
                        note(L("اشتراكك يسمح باتصال واحد، فأثناء التسجيل تقدر تشاهد نفس القناة فقط، أو ملفاتك المحفوظة.", "Your subscription allows one connection, so while recording you can only watch the same channel or saved files."))
                    }
                }
            }
            .padding(20).padding(.top, 10)
        }
        .foregroundStyle(TA.text)
        .glassSheet()
        .task {
            now = await app.guide(for: channel.streamID).first { $0.start <= .now && $0.end > .now }
            if !chosen, !mine { choice = now == nil ? .hours(2) : .programme }
        }
    }

    private var hours: Int {
        // What this channel really uses, once enough of it has been saved.
        let rate = recorder.isRecording(channel) && recorder.seconds > 30 ? Double(recorder.bytes) / recorder.seconds : 640_000
        return Int(Double(max(Recorder.freeSpace - 500_000_000, 0)) / max(rate, 1) / 3600)
    }
    private func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }
    private func end(_ choice: Choice) -> Date? {
        switch choice {
        case .programme: now?.end.addingTimeInterval(Recorder.extra)
        case .hours(let n): .now.addingTimeInterval(Double(n) * 3600)
        case .manual: nil
        }
    }
    private func option(_ value: Choice, _ title: String, _ text: String?, _ running: Bool, last: Bool = false) -> some View {
        let on = running && !chosen ? value == .manual && recorder.stopAt == nil : choice == value
        return Button { choice = value; chosen = true; if running { recorder.extend(to: end(value)) } } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.ta(.callout, .semibold))
                    if let text { Text(text).font(.ta(.caption)).foregroundStyle(TA.muted) }
                }
                Spacer()
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.ta(.title3)).foregroundStyle(on ? TA.live : TA.muted)
            }
            .padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
            .overlay(alignment: .bottom) { if !last { Rectangle().fill(TA.line).frame(height: 1) } }
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func note(_ text: String) -> some View { Text(text).font(.ta(.footnote)).foregroundStyle(TA.muted).frame(maxWidth: .infinity, alignment: .leading) }
    private func main(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) { Image(systemName: icon).foregroundStyle(.red); Text(title) }.font(.ta(.headline)).foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: 52).glass(Capsule(), tint: .white.opacity(0.92), interactive: true).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Recordings, favourites, downloads and what was watched, in one place.
struct LibraryView: View {
    enum Section: String, CaseIterable {
        case recordings, list, downloads, seen
        static var order: [Section] { Brand.cinema ? [.list, .downloads, .seen, .recordings] : allCases }
    }
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var section = Section(rawValue: UserDefaults.standard.string(forKey: "librarySection") ?? "") ?? Section.order[0]
    @State private var removing: Recording?
    @State private var renaming: Recording?
    @State private var name = ""
    private var recorder: Recorder { .shared }
    private let two = [GridItem(.adaptive(minimum: 158), spacing: 12)]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                PageHead(title: Brand.cinema ? L("قائمتي", "My list") : L("المكتبة", "Library"))
                ScrollView(.horizontal, showsIndicators: false) {
                    GlassGroup(spacing: 6) {
                        HStack(spacing: 9) { ForEach(Section.order, id: \.self) { s in Chip(title: title(s), selected: s == section) { withAnimation(.smooth(duration: 0.25)) { section = s } } } }
                            .padding(.horizontal, 18).padding(.vertical, 6)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                switch section {
                case .recordings: recordings
                case .list: favourites
                case .downloads: DownloadsList()
                case .seen: seen
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .foregroundStyle(TA.text).screenBackground()
            .toolbar(.hidden, for: .navigationBar)
            .mediaDestinations()
        }
        .confirmationDialog(L("حذف هذا التسجيل؟", "Delete this recording?"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { r in
            Button(L("حذف \(r.title)", "Delete \(r.title)"), role: .destructive) { recorder.remove(r) }
        }
        .alert(L("اسم التسجيل", "Recording name"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(L("الاسم", "Name"), text: $name)
            Button(L("حفظ", "Save")) { if let renaming { recorder.rename(renaming, name) } }
            Button(L("إلغاء", "Cancel"), role: .cancel) {}
        }
    }
    private func title(_ s: Section) -> String {
        switch s { case .recordings: L("تسجيلاتي", "Recordings"); case .list: Brand.cinema ? L("المحفوظات", "Saved") : L("قائمتي", "My list"); case .downloads: L("التنزيلات", "Downloads"); case .seen: L("شوهدت", "Watched") }
    }

    // MARK: Recordings

    private var recordings: some View {
        let entries = app.recordings, plans = recorder.plans.filter { $0.account == app.current?.id }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let problem = recorder.problem {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(TA.star)
                        Text(problem).font(.ta(.subheadline)).frame(maxWidth: .infinity, alignment: .leading)
                        Button { recorder.problem = nil } label: { Image(systemName: "xmark").foregroundStyle(TA.muted) }.buttonStyle(.plain).accessibilityLabel(L("إخفاء", "Dismiss"))
                    }
                    .padding(15).glassCard(22)
                }
                if entries.isEmpty, plans.isEmpty {
                    EmptyNote(icon: "record.circle", title: L("ما عندك تسجيلات بعد", "No recordings yet"), text: L("افتح أي قناة واضغط زر التسجيل، والمباراة تنحفظ هنا.", "Open a channel and press record. It is saved here.")).padding(.top, 60)
                }
                LazyVGrid(columns: two, spacing: 12) { ForEach(entries) { card($0) } }
                if !plans.isEmpty {
                    Text(L("تسجيل قادم", "Coming up")).font(.ta(.title3, .bold)).padding(.top, 6)
                    ForEach(plans) { plan in
                        HStack(spacing: 12) {
                            ChannelLogo(link: plan.channel.artwork, size: 46)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(plan.title).font(.ta(.callout, .semibold)).lineLimit(1)
                                Text(verbatim: "\(plan.start.formatted(.dateTime.weekday(.wide).hour().minute().locale(AppLanguage.current.locale))) · \(plan.channel.title)").font(.ta(.caption)).foregroundStyle(TA.muted).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Button { recorder.cancel(plan) } label: { Image(systemName: "xmark").foregroundStyle(TA.muted).frame(width: 44, height: 44).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(L("إلغاء التسجيل", "Cancel recording"))
                        }
                        .padding(12).glassCard(22)
                    }
                    Text(L("نذكّرك قبل الموعد بـ5 دقائق. افتح التطبيق وقتها حتى يبدأ التسجيل، لأن الآيفون ما يسمح يبدأ والتطبيق مسكّر.", "You'll get a reminder 5 minutes before. Open the app then, because iPhone doesn't let a closed app start recording."))
                        .font(.ta(.footnote)).foregroundStyle(TA.muted)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
        }
    }
    private func card(_ r: Recording) -> some View {
        let running = r.id == recorder.active
        return Button { player.play(r.playItem, app: app) } label: {
            Color.clear.aspectRatio(1, contentMode: .fit)
                .overlay { RemoteImage(link: r.playItem.artwork, maxPixel: 640, placeholder: "tv") }
                .overlay { LinearGradient(stops: [.init(color: .black.opacity(0.25), location: 0), .init(color: .clear, location: 0.35), .init(color: .black.opacity(0.85), location: 1)], startPoint: .top, endPoint: .bottom) }
                .overlay(alignment: .topLeading) {
                    if running {
                        HStack(spacing: 6) { Circle().fill(TA.live).frame(width: 8, height: 8); Text(L("يسجّل", "REC")).font(.ta(.caption2, .bold)) }
                            .padding(.horizontal, 10).frame(height: 28).glass(Capsule(), tint: TA.live.opacity(0.3)).padding(10)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(r.title).font(.ta(.subheadline, .bold)).lineLimit(1)
                        Text(verbatim: "\(clock(running ? recorder.seconds : r.seconds)) · \((running ? recorder.bytes : r.bytes).formatted(.byteCount(style: .file)))").font(.ta(.caption2)).foregroundStyle(TA.text.opacity(0.8)).lineLimit(1).monospacedDigit()
                        if let saved = app.history(for: r.playItem.id), saved.position > 15 { ProgressStrip(value: saved.progress).padding(.top, 3) }
                    }
                    .padding(13)
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(TA.line))
                .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(PressStyle()).accessibilityElement(children: .combine)
        .contextMenu {
            if running { Button(L("إيقاف وحفظ", "Stop and save"), systemImage: "stop.fill") { recorder.stop() } }
            Button(L("تغيير الاسم", "Rename"), systemImage: "pencil") { name = r.title; renaming = r }
            Button(L("حذف", "Delete"), systemImage: "trash", role: .destructive) { removing = r }
        }
    }

    // MARK: The rest

    private var favourites: some View {
        let movies = app.user.movies.compactMap { app.movies.snapshot.byID[$0] }, shows = app.user.shows.compactMap { app.shows.snapshot.byID[$0] }
        let channels = app.user.channels.compactMap { app.live.snapshot.byID[$0] }
        return ScrollView {
            LazyVStack(spacing: 14) {
                if movies.isEmpty, shows.isEmpty, channels.isEmpty {
                    EmptyNote(icon: "heart", title: L("قائمتك فارغة", "Your list is empty"), text: L("اضغط القلب على أي فيلم أو مسلسل أو قناة.", "Tap the heart on any film, series or channel.")).padding(.top, 60)
                }
                if !movies.isEmpty || !shows.isEmpty {
                    LazyVGrid(columns: posterColumns, spacing: 16) { ForEach(movies) { MovieLink(movie: $0) }; ForEach(shows) { ShowLink(show: $0) } }
                }
                ForEach(channels) { c in ChannelRow(channel: c) { player.play(c.playItem, queue: channels.map(\.playItem), app: app) } }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
    }
    private var seen: some View {
        let entries = app.user.history.filter { !$0.item.isLive && !app.isConcealed($0.item) && ($0.item.catchupStart?.hasPrefix("rec:") != true || recorder.recording(for: $0.item) != nil) }.prefix(100)
        return ScrollView {
            LazyVStack(spacing: 10) {
                if entries.isEmpty { EmptyNote(icon: "clock", title: L("ما شاهدت شيئًا بعد", "Nothing watched yet")).padding(.top, 60) }
                ForEach(entries) { entry in
                    let item = recorder.recording(for: entry.item)?.playItem ?? entry.item
                    Button { player.play(item, app: app) } label: {
                        HStack(spacing: 13) {
                            Color.clear.frame(width: 104, height: 60).overlay { RemoteImage(link: item.artwork) }.clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.title).font(.ta(.subheadline, .semibold)).lineLimit(1)
                                if !item.subtitle.isEmpty { Text(item.subtitle).font(.ta(.caption)).foregroundStyle(TA.muted).lineLimit(1) }
                                if entry.isFinished { Label(L("مكتمل", "Finished"), systemImage: "checkmark.circle.fill").font(.ta(.caption)).foregroundStyle(TA.accent) } else { ProgressStrip(value: entry.progress) }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(10).glassCard(22, interactive: true).contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .contextMenu { Button(L("إزالة من القائمة", "Remove from list"), systemImage: "xmark", role: .destructive) { app.forget(entry) } }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
    }
}
