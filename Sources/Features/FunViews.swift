import SwiftUI

enum FunRoute: Hashable { case night, recap, mine, multi, guess, moments }

struct FunShelf: View {
    var body: some View {
        GlassGroup(spacing: 10) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 11), GridItem(.flexible())], spacing: 11) {
                card(.night, "moon.stars.fill", L("سهرة الليلة", "Tonight"))
                card(.multi, "rectangle.split.2x2.fill", L("4 قنوات معًا", "Four channels"))
                card(.mine, "infinity.circle.fill", L("قنواتي", "My channels"))
                card(.recap, "trophy.fill", L("ملخصي", "My recap"))
                card(.guess, "gamecontroller.fill", L("خمّن الفيلم", "Guess the film"))
                card(.moments, "bookmark.fill", L("لحظاتي", "My moments"))
            }
        }
        .padding(.horizontal, 16)
    }
    private func card(_ route: FunRoute, _ icon: String, _ title: String) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: 11) {
                Image(systemName: icon).font(.title3).foregroundStyle(TA.accent)
                Text(title).font(.ta(.subheadline, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(TA.text).frame(maxWidth: .infinity, minHeight: 62).glassCard(24, interactive: true)
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }
}

// MARK: Shake

extension Notification.Name { static let deviceShaken = Notification.Name("deviceShaken") }
extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake { NotificationCenter.default.post(name: .deviceShaken, object: nil) }
        super.motionEnded(motion, with: event)
    }
}

// MARK: Tonight

extension Mood {
    var title: String {
        switch self {
        case .laugh: L("أريد أضحك", "Make me laugh")
        case .action: L("أكشن وحماس", "Action")
        case .scary: L("رعب", "Scare me")
        case .drama: L("دراما ومشاعر", "Drama")
        case .family: L("مع العائلة", "Family")
        case .any: L("فاجئني!", "Surprise me!")
        }
    }
    var icon: String {
        switch self { case .laugh: "face.smiling.inverse"; case .action: "flame.fill"; case .scary: "eye.fill"; case .drama: "heart.fill"; case .family: "house.fill"; case .any: "sparkles" }
    }
    var colors: [Color] {
        switch self {
        case .laugh: [.yellow, .orange]
        case .action: [.orange, .red]
        case .scary: [.purple, .black]
        case .drama: [.pink, .purple]
        case .family: [.green, .teal]
        case .any: [.cyan, .indigo]
        }
    }
}
extension Evening {
    var title: String {
        switch self {
        case .short: L("ساعة ونص", "90 minutes")
        case .normal: L("ساعتين", "Two hours")
        case .long: L("سهرة طويلة", "A long night")
        case .any: L("مو مهم", "Any length")
        }
    }
}

struct NightView: View {
    /// Used by the automated screenshots to deal straight away.
    var demo = false
    private struct Pick: Identifiable { let movie: Movie; let info: MovieInfo?; var open = false; var id: Int { movie.id } }
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var mood: Mood?
    @State private var evening: Evening?
    @State private var picks: [Pick] = []
    @State private var dealt = Set<Int>()
    @State private var busy = false
    @State private var round = 0
    @State private var work: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                if mood == nil { moods.transition(.opacity) } else if evening == nil { evenings.transition(.opacity) } else { table.transition(.opacity) }
            }
            .padding(18).padding(.bottom, 24).frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .foregroundStyle(TA.text)
        .background { ZStack { Backdrop(); LinearGradient(colors: [(mood?.colors.first ?? .clear).opacity(0.28), .clear], startPoint: .top, endPoint: .center).ignoresSafeArea() } }
        .animation(.smooth(duration: 0.4), value: mood).animation(.smooth(duration: 0.4), value: evening)
        .navigationTitle(L("سهرة الليلة", "Tonight")).toolbarTitleDisplayMode(.inline)
        .toolbar {
            if mood != nil { ToolbarItem(placement: .topBarTrailing) { Button(L("من جديد", "Restart")) { work?.cancel(); busy = false; mood = nil; evening = nil; picks = [] } } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .deviceShaken)) { _ in if evening != nil, !busy, player.presentation != .full { deal() } }
        .sensoryFeedback(.impact(weight: .heavy), trigger: round)
        .sensoryFeedback(.success, trigger: picks.filter(\.open).count)
        .onDisappear { work?.cancel(); busy = false }
        .task {
            guard demo else { return }
            mood = .any; evening = .any; deal()
            for _ in 0..<40 where busy || picks.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
            NSLog("TEST night picks=%d", picks.count)
            for i in picks.indices.prefix(2) { withAnimation(.spring(duration: 0.7)) { picks[i].open = true } }
        }
    }

    private var moods: some View {
        VStack(spacing: 18) {
            Text(L("شنو مزاجك؟", "What are you in the mood for?")).font(.ta(.largeTitle, .bold)).multilineTextAlignment(.center).padding(.vertical, 10)
            GlassGroup(spacing: 12) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], spacing: 14) {
                    ForEach(Mood.allCases) { m in
                        Button { mood = m } label: {
                            VStack(spacing: 14) {
                                Image(systemName: m.icon).font(.system(size: 40)).foregroundStyle(LinearGradient(colors: m == .scary ? [.purple, .indigo] : m.colors, startPoint: .top, endPoint: .bottom))
                                Text(m.title).font(.ta(.headline))
                            }
                            .frame(maxWidth: .infinity, minHeight: 138).glassCard(30, tint: m.colors[0].opacity(0.14), interactive: true)
                            .contentShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }
        }
    }

    private var evenings: some View {
        VStack(spacing: 14) {
            Text(L("كم عندك وقت؟", "How much time do you have?")).font(.ta(.largeTitle, .bold)).multilineTextAlignment(.center).padding(.vertical, 10)
            ForEach(Evening.allCases) { e in
                Button { evening = e; deal() } label: {
                    Text(e.title).font(.ta(.title3, .semibold)).frame(maxWidth: .infinity, minHeight: 72).glassCard(28, interactive: true).contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                }
                .buttonStyle(PressStyle())
            }
        }
    }

    @ViewBuilder private var table: some View {
        if busy {
            VStack(spacing: 16) { ProgressView().controlSize(.large); Text(L("نخلط البطاقات…", "Shuffling the cards…")).font(.ta(.headline)).foregroundStyle(TA.muted) }.padding(.top, 160)
        } else if picks.isEmpty {
            EmptyNote(icon: "film.stack", title: L("ما لقينا فيلمًا يناسب", "Nothing fits"), text: L("جرّب مزاجًا أو وقتًا ثانيًا.", "Try another mood or length.")).padding(.top, 80)
        } else {
            Text(picks.contains { !$0.open } ? L("اقلب البطاقات", "Turn the cards") : L("أي واحد؟", "Which one?")).font(.ta(.largeTitle, .bold))
            ForEach($picks) { $pick in
                FlipCard(angle: pick.open ? 180 : 0) { face(pick) } back: { back }
                    .frame(height: 196)
                    .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .onTapGesture { if !pick.open { withAnimation(.spring(duration: 0.7, bounce: 0.25)) { pick.open = true } } }
                    .accessibilityElement(children: pick.open ? .contain : .ignore)
                    .accessibilityLabel(pick.open ? pick.movie.name : L("بطاقة مقلوبة", "Face-down card")).accessibilityAddTraits(pick.open ? [] : .isButton)
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
            }
            Button { deal() } label: {
                Label(L("غيّرهم، أو هز الجوال", "Deal again, or shake"), systemImage: "iphone.gen3.radiowaves.left.and.right").font(.ta(.headline))
                    .frame(maxWidth: .infinity, minHeight: 54).glass(Capsule(), interactive: true).contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var back: some View {
        ZStack {
            LinearGradient(colors: mood?.colors ?? [TA.accent, TA.indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image("Mark").resizable().scaledToFit().frame(height: 110).opacity(0.9).shadow(color: .black.opacity(0.4), radius: 14)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.35)))
    }

    private func face(_ pick: Pick) -> some View {
        HStack(spacing: 14) {
            NavigationLink(value: pick.movie) {
                Color.clear.frame(width: 118).overlay { RemoteImage(link: pick.movie.poster) }.clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .accessibilityLabel(L("تفاصيل \(pick.movie.name)", "\(pick.movie.name) details"))
            VStack(alignment: .leading, spacing: 6) {
                Text(pick.movie.name).font(.ta(.headline, .bold)).lineLimit(2)
                HStack(spacing: 8) {
                    if pick.movie.rating > 0 { Image(systemName: "star.fill").foregroundStyle(TA.star); Text(pick.movie.rating, format: .number.precision(.fractionLength(1))) }
                    if let d = pick.info?.duration, d > 0 { Text(clock(d)) }
                }
                .font(.ta(.caption)).foregroundStyle(TA.muted)
                if let plot = pick.info?.plot { Text(plot).font(.ta(.caption)).foregroundStyle(TA.text.opacity(0.8)).lineLimit(3) }
                Spacer(minLength: 0)
                Button { player.play(pick.movie.playItem(ext: pick.info?.ext), app: app) } label: {
                    Label(L("هذا!", "This one!"), systemImage: "play.fill").font(.ta(.subheadline, .bold)).foregroundStyle(TA.accentInk)
                        .frame(maxWidth: .infinity, minHeight: 44).glass(Capsule(), tint: TA.accent, interactive: true).contentShape(Capsule())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain).padding(12).frame(maxHeight: .infinity).glassCard(28)
    }

    private func deal() {
        guard let mood, let evening, let client = app.client else { return }
        work?.cancel()
        busy = true
        round += 1
        withAnimation { picks = [] }
        let watched = Set(app.user.history.filter { $0.item.kind == .movie }.map(\.item.streamID))
        work = Task {
            let movies = app.movies.snapshot, seen = watched.union(dealt)
            var pool = await Task.detached { mood.pool(movies, excluding: seen) }.value
            // Everything that fits has been dealt already, so start over.
            if pool.sure.count + pool.maybe.count < 3 { dealt = []; pool = await Task.detached { mood.pool(movies, excluding: watched) }.value }
            var chosen: [Pick] = [], spare: [Pick] = []
            let queue = pool.sure.map { ($0, true) } + pool.maybe.map { ($0, false) }
            // A few at a time: enough to be quick without flooding the provider.
            for start in stride(from: 0, to: queue.count, by: 4) where chosen.count < 3 {
                let batch = queue[start..<min(start + 4, queue.count)]
                let infos = await withTaskGroup(of: (Int, MovieInfo?).self) { group in
                    for (movie, _) in batch { group.addTask { (movie.id, try? await client.movieInfo(movie.id)) } }
                    return await group.reduce(into: [Int: MovieInfo]()) { if let info = $1.1 { $0[$1.0] = info } }
                }
                if Task.isCancelled { return }
                for (movie, sure) in batch {
                    let info = infos[movie.id]
                    guard sure || mood.matches(info?.genre ?? "") else { continue }
                    switch evening.fits(info?.duration ?? 0) {
                    case true?: chosen.append(Pick(movie: movie, info: info))
                    case nil: spare.append(Pick(movie: movie, info: info))
                    default: break
                    }
                }
            }
            if Task.isCancelled { return }
            let final = Array((chosen + spare).prefix(3))
            dealt.formUnion(final.map(\.id))
            busy = false
            withAnimation(.spring(duration: 0.6, bounce: 0.3)) { picks = final }
        }
    }
}

/// Shows its back below 90 degrees and its front above.
private struct FlipCard<Front: View, Back: View>: View, Animatable {
    var angle: Double
    @ViewBuilder var front: Front
    @ViewBuilder var back: Back
    var animatableData: Double { get { angle } set { angle = newValue } }
    var body: some View {
        ZStack {
            if angle < 90 { back } else { front.rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0)) }
        }
        .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
    }
}

// MARK: Recap

extension Badge {
    var title: String {
        switch self {
        case .starter: L("أول ساعة", "First hour")
        case .night: L("سهران الليل", "Night owl")
        case .marathon: L("ماراثون", "Marathon")
        case .loyal: L("ما يغيب", "Regular")
        case .fan: L("مشجع", "Superfan")
        case .cinema: L("سينمائي", "Film buff")
        case .explorer: L("مستكشف", "Explorer")
        case .legend: L("أسطورة", "Legend")
        }
    }
    var how: String {
        switch self {
        case .starter: L("ساعة مشاهدة", "Watch for an hour")
        case .night: L("ساعتين بعد منتصف الليل", "Two hours after midnight")
        case .marathon: L("5 ساعات بيوم واحد", "Five hours in a day")
        case .loyal: L("7 أيام ورا بعض", "Seven days in a row")
        case .fan: L("5 ساعات رياضة", "Five hours of sport")
        case .cinema: L("كمّل 10 أفلام أو حلقات", "Finish 10 films or episodes")
        case .explorer: L("25 عنوانًا مختلفًا", "25 different titles")
        case .legend: L("100 ساعة", "100 hours")
        }
    }
    var icon: String {
        switch self {
        case .starter: "play.circle.fill"
        case .night: "moon.zzz.fill"
        case .marathon: "figure.run"
        case .loyal: "calendar"
        case .fan: "sportscourt.fill"
        case .cinema: "popcorn.fill"
        case .explorer: "safari.fill"
        case .legend: "crown.fill"
        }
    }
}

struct RecapView: View {
    @Environment(AppModel.self) private var app
    @State private var card: Image?

    var body: some View {
        let stats = app.user.stats, streak = stats.streak()
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 4) {
                    ProfileAvatar(profile: app.profile, size: 84)
                    Text(stats.total / 3600, format: .number.precision(.fractionLength(stats.total < 36000 ? 1 : 0))).font(.system(size: 76, weight: .black, design: .rounded))
                        .foregroundStyle(LinearGradient(colors: [TA.text, TA.accent], startPoint: .top, endPoint: .bottom))
                    Text(L("ساعة مشاهدة", "hours watched")).font(.ta(.headline)).foregroundStyle(TA.muted)
                }
                .padding(.top, 8)
                VStack(spacing: 14) {
                    Label(streak > 0 ? streakText(streak) : L("ابدأ سلسلتك اليوم", "Start a streak today"), systemImage: "flame.fill").font(.ta(.headline)).foregroundStyle(streak > 0 ? TA.star : TA.muted)
                    HStack {
                        ForEach(stats.week(), id: \.date) { day in
                            VStack(spacing: 6) {
                                Image(systemName: day.watched ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(day.watched ? TA.accent : TA.muted.opacity(0.5))
                                Text(day.date, format: .dateTime.weekday(.narrow)).font(.ta(.caption2)).foregroundStyle(TA.muted)
                            }
                            .frame(maxWidth: .infinity).accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(day.date, format: .dateTime.weekday(.wide))).accessibilityValue(day.watched ? L("شاهدت", "Watched") : L("لا", "Not watched"))
                        }
                    }
                }
                .padding(18).glassCard(28)
                let top = stats.top(5)
                if !top.isEmpty {
                    VStack(alignment: .leading, spacing: 13) {
                        Text(L("الأكثر مشاهدة", "Most watched")).font(.ta(.headline, .bold))
                        ForEach(Array(top.enumerated()), id: \.offset) { i, row in
                            HStack(spacing: 12) {
                                Text(verbatim: "\(i + 1)").font(.ta(.title3, .bold)).foregroundStyle(TA.accent).frame(width: 24)
                                Text(row.title).font(.ta(.subheadline)).lineLimit(1)
                                Spacer()
                                Text(clock(row.seconds)).font(.ta(.caption)).monospacedDigit().foregroundStyle(TA.muted)
                            }
                        }
                    }
                    .padding(18).glassCard(28)
                }
                Text(L("ألقابك", "Your badges")).font(.ta(.title3, .bold)).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(Badge.allCases) { badge in
                        let done = badge.progress(stats, streak: streak)
                        VStack(spacing: 7) {
                            Image(systemName: badge.icon).font(.system(size: 32)).foregroundStyle(done >= 1 ? TA.star : TA.muted.opacity(0.6)).frame(height: 40)
                            Text(badge.title).font(.ta(.subheadline, .bold))
                            Text(badge.how).font(.ta(.caption)).foregroundStyle(TA.muted).lineLimit(1).minimumScaleFactor(0.8)
                            if done < 1 { ProgressStrip(value: done).padding(.horizontal, 14) } else { Text(L("حصلت عليه", "Earned")).font(.ta(.caption2, .bold)).foregroundStyle(TA.star) }
                        }
                        .padding(14).frame(maxWidth: .infinity, minHeight: 142).glassCard(24, tint: done >= 1 ? TA.star.opacity(0.16) : nil)
                        .accessibilityElement(children: .combine)
                    }
                }
                Text(L("يبدأ العد من هذه النسخة، ويبقى داخل جهازك فقط.", "Counting starts with this version and stays on this device.")).font(.ta(.footnote)).foregroundStyle(TA.muted)
            }
            .padding(16).padding(.bottom, 20).frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .foregroundStyle(TA.text).screenBackground()
        .navigationTitle(L("ملخصي", "My recap")).toolbarTitleDisplayMode(.inline)
        .toolbar {
            if let card {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: card, preview: SharePreview(L("ملخصي في TA TV", "My TA TV recap"), image: card)) { Image(systemName: "square.and.arrow.up") }.accessibilityLabel(L("مشاركة", "Share"))
                }
            }
        }
        .task {
            let renderer = ImageRenderer(content: RecapCard(profile: app.profile, stats: stats, streak: streak).readingDirection())
            renderer.scale = 3
            card = renderer.uiImage.map { Image(uiImage: $0) }
        }
    }
}

/// The picture people share. Drawn without glass, which can't be rendered into an image.
private struct RecapCard: View {
    let profile: Profile
    let stats: WatchStats
    let streak: Int
    var body: some View {
        VStack(spacing: 14) {
            Image("Mark").resizable().scaledToFit().frame(height: 70)
            ProfileAvatar(profile: profile, size: 92)
            Text(profile.name).font(.ta(.title2, .bold))
            Text(stats.total / 3600, format: .number.precision(.fractionLength(stats.total < 36000 ? 1 : 0))).font(.system(size: 92, weight: .black, design: .rounded)).foregroundStyle(TA.accent)
            Text(L("ساعة مشاهدة على TA TV", "hours on TA TV")).font(.ta(.headline))
            if streak > 1 { Label(streakText(streak), systemImage: "flame.fill").font(.ta(.headline)).foregroundStyle(TA.star) }
            VStack(spacing: 8) { ForEach(Array(stats.top(3).enumerated()), id: \.offset) { i, row in Text(verbatim: "\(i + 1). \(row.title)").font(.ta(.subheadline)).lineLimit(1) } }.padding(.top, 6)
            HStack(spacing: 18) { ForEach(Badge.allCases.filter { $0.progress(stats, streak: streak) >= 1 }) { Image(systemName: $0.icon).font(.title2).foregroundStyle(TA.star) } }.padding(.top, 8)
            Spacer(minLength: 0)
            Text(verbatim: "taplus.app").font(.ta(.caption)).foregroundStyle(TA.muted)
        }
        .padding(28).frame(width: 360, height: 640).foregroundStyle(TA.text)
        .background { ZStack { TA.ground; LinearGradient(colors: [TA.indigo, TA.second.opacity(0.6), TA.ground], startPoint: .topLeading, endPoint: .bottom) } }
    }
}

// MARK: Personal channels

struct MyChannelsView: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var editing: MyChannel?
    @State private var starting: UUID?
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text(L("اختر أفلامك ومسلسلاتك، ونشغّلها لك ورا بعض مثل قناة تلفزيون.", "Pick films and series, and they play one after another like a TV channel.")).font(.ta(.subheadline)).foregroundStyle(TA.muted).multilineTextAlignment(.center).padding(.vertical, 6)
                if let problem { Text(problem).font(.ta(.subheadline)).foregroundStyle(TA.live) }
                ForEach(app.user.mine) { channel in
                    HStack(spacing: 14) {
                        Button { start(channel) } label: {
                            HStack(spacing: 14) {
                                AvatarFace(photo: nil, avatar: channel.symbol, size: 60)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(channel.name).font(.ta(.headline, .bold)).lineLimit(1)
                                    Text(L("\(channel.shows.count) مسلسل · \(channel.movies.count) فيلم", "\(channel.shows.count) series · \(channel.movies.count) films")).font(.ta(.caption)).foregroundStyle(TA.muted)
                                }
                                Spacer()
                                if starting == channel.id { ProgressView() } else { Image(systemName: "play.fill").font(.title3).foregroundStyle(TA.accent) }
                            }
                            .contentShape(Rectangle())
                        }
                        .disabled(starting != nil)
                        Button { editing = channel } label: { Image(systemName: "pencil").frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel(L("تعديل \(channel.name)", "Edit \(channel.name)"))
                    }
                    .buttonStyle(.plain).padding(14).glassCard(28, interactive: true)
                }
                Button { editing = MyChannel(name: "", symbol: (app.user.mine.count + 6) % Avatar.all.count) } label: {
                    Label(L("قناة جديدة", "New channel"), systemImage: "plus").font(.ta(.headline)).frame(maxWidth: .infinity, minHeight: 58).glass(Capsule(), interactive: true).contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(16).frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .foregroundStyle(TA.text).screenBackground()
        .navigationTitle(L("قنواتي", "My channels")).toolbarTitleDisplayMode(.inline)
        .sheet(item: $editing) { MyChannelEditor(channel: $0) }
    }

    private func start(_ channel: MyChannel) {
        starting = channel.id
        problem = nil
        Task {
            let queue = await app.lineup(channel)
            starting = nil
            if let first = queue.first { player.play(first, queue: queue, app: app, continuous: true) } else {
                problem = L("ما قدرنا نجيب محتوى هذه القناة. تأكد من الاتصال وأن العناوين ما زالت في اشتراكك.", "This channel's titles couldn't be loaded. Check your connection and that they're still in your subscription.")
            }
        }
    }
}

struct MyChannelEditor: View {
    @State var channel: MyChannel
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var shows: [Show] = []
    @State private var movies: [Movie] = []

    var body: some View {
        let isNew = !app.user.mine.contains { $0.id == channel.id }
        NavigationStack {
            List {
                Group {
                    Section {
                        TextField(L("اسم القناة، مثلًا: كوميديا الليل", "Channel name, e.g. Late laughs"), text: $channel.name)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(Avatar.all.indices, id: \.self) { i in
                                    Button { channel.symbol = i } label: { AvatarFace(photo: nil, avatar: i, size: 44).padding(3).overlay(Circle().strokeBorder(channel.symbol == i ? TA.accent : .clear, lineWidth: 3)) }
                                        .buttonStyle(.plain).accessibilityLabel(L("رمز \(i + 1)", "Symbol \(i + 1)")).accessibilityAddTraits(channel.symbol == i ? .isSelected : [])
                                }
                            }
                        }
                        Toggle(L("حلقات عشوائية", "Shuffle episodes"), isOn: $channel.shuffled)
                    } footer: { Text(L("بدونها تكمل كل مسلسل من آخر حلقة شاهدتها.", "When off, each series continues from the last episode you watched.")).font(.ta(.footnote)) }
                    Section { ForEach(shows) { s in row(s.name, s.poster, channel.shows.contains(s.id)) { toggle(&channel.shows, s.id) } } } header: { if !shows.isEmpty { FormHead(L("المسلسلات", "Series")) } }
                    Section { ForEach(movies) { m in row(m.name, m.poster, channel.movies.contains(m.id)) { toggle(&channel.movies, m.id) } } } header: { if !movies.isEmpty { FormHead(L("الأفلام", "Movies")) } }
                    if !isNew { Section { Button(L("حذف القناة", "Delete channel"), role: .destructive) { app.removeMine(channel); dismiss() } } }
                }
                .listRowBackground(TA.row)
            }
            .glassForm()
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: L("ابحث وأضف", "Search to add"))
            .navigationTitle(isNew ? L("قناة جديدة", "New channel") : L("تعديل القناة", "Edit channel")).toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("حفظ", "Save")) { channel.name = String(channel.name.trimmingCharacters(in: .whitespaces).prefix(30)); app.storeMine(channel); dismiss() }
                        .disabled(channel.name.trimmingCharacters(in: .whitespaces).isEmpty || channel.shows.isEmpty && channel.movies.isEmpty)
                }
            }
        }
        .foregroundStyle(TA.text).glassSheet()
        .task(id: text) {
            if !text.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
            if Task.isCancelled { return }
            let query = text.trimmingCharacters(in: .whitespaces), s = app.shows.snapshot, m = app.movies.snapshot
            if query.isEmpty {
                // What's already in the channel, then favourites, then a few suggestions.
                func pick<T: CatalogItem>(_ chosen: [Int], _ favorites: [Int], _ all: CatalogSnapshot<T>) -> [T] {
                    var seen = Set<Int>()
                    return Array((chosen + favorites).compactMap { all.byID[$0] } + all.items.prefix(12)).filter { seen.insert($0.id).inserted }
                }
                shows = pick(channel.shows, app.user.shows, s)
                movies = pick(channel.movies, app.user.movies, m)
            } else {
                let found = await Task.detached(priority: .userInitiated) { (s.search(query, limit: 25), m.search(query, limit: 25)) }.value
                if !Task.isCancelled { (shows, movies) = found }
            }
        }
    }
    private func toggle(_ list: inout [Int], _ id: Int) { if let i = list.firstIndex(of: id) { list.remove(at: i) } else { list.append(id) } }
    private func row(_ title: String, _ poster: String?, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Color.clear.frame(width: 38, height: 56).overlay { RemoteImage(link: poster, maxPixel: 200) }.clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(title).lineLimit(2)
                Spacer()
                Image(systemName: on ? "checkmark.circle.fill" : "plus.circle").font(.title3).foregroundStyle(on ? TA.accent : TA.muted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}
