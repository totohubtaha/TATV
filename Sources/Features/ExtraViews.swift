import SwiftUI

// MARK: Guess the film

struct GuessView: View {
    /// Used by the automated screenshots to begin straight away.
    var demo = false
    @Environment(AppModel.self) private var app
    @State private var round: GuessRound?
    @State private var poster: UIImage?
    @State private var left = 1.0
    @State private var picked: Int?
    @State private var score = 0
    @State private var lives = 3
    @State private var used = Set<Int>()
    @State private var phase = Phase.ready
    @State private var game: Task<Void, Never>?
    private enum Phase { case ready, loading, asking, shown, over }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                switch phase {
                case .ready: intro
                case .over: result
                default: board
                }
            }
            .padding(18).frame(maxWidth: 520).frame(maxWidth: .infinity)
        }
        .foregroundStyle(TA.text).screenBackground()
        .navigationTitle(L("خمّن الفيلم", "Guess the film")).toolbarTitleDisplayMode(.inline)
        .sensoryFeedback(trigger: picked) { _, new in new.map { $0 == round?.answer.id ? .success : .error } }
        .onAppear { if demo, phase == .ready { begin() } }
        .onDisappear { game?.cancel(); if phase != .over { phase = .ready } }
    }

    private var intro: some View {
        VStack(spacing: 16) {
            Image(systemName: "gamecontroller.fill").font(.system(size: 54)).foregroundStyle(TA.accent).padding(.top, 40)
            Text(L("البوستر يوضح شوي شوي", "The poster slowly clears")).font(.ta(.title2, .bold)).multilineTextAlignment(.center)
            Text(L("خمّن اسم الفيلم بسرعة وتاخذ نقاط أكثر. عندك 3 محاولات، والأفلام من اشتراكك.", "Name the film early for more points. You have 3 lives, and the films come from your subscription."))
                .foregroundStyle(TA.muted).multilineTextAlignment(.center)
            if app.user.guessBest > 0 { best }
            Button { begin() } label: { PrimaryLabel(title: L("ابدأ", "Start"), icon: "play.fill") }.buttonStyle(.plain)
                .disabled(app.movies.snapshot.items.count < 4)
        }
        .padding(24).glassCard(30)
    }
    private var best: some View {
        Label(L("أفضل نتيجة: \(app.user.guessBest)", "Best score: \(app.user.guessBest)"), systemImage: "trophy.fill").font(.ta(.subheadline, .semibold)).foregroundStyle(TA.star)
    }

    private var board: some View {
        VStack(spacing: 16) {
            HStack {
                HStack(spacing: 5) { ForEach(0..<3, id: \.self) { Image(systemName: $0 < lives ? "heart.fill" : "heart").foregroundStyle($0 < lives ? TA.live : TA.muted) } }
                    .accessibilityElement(children: .ignore).accessibilityLabel(L("باقي \(lives) محاولات", "\(lives) lives left"))
                Spacer()
                Text(score, format: .number).font(.ta(.title3, .bold)).monospacedDigit().contentTransition(.numericText())
            }
            .padding(.horizontal, 18).frame(height: 48).glass(Capsule())
            Color.clear.aspectRatio(3 / 4, contentMode: .fit).frame(maxHeight: 330)
                .overlay {
                    if let poster {
                        Image(uiImage: poster).resizable().scaledToFill()
                            .blur(radius: phase == .asking ? 6 + 34 * left : 0, opaque: true)
                            .saturation(phase == .asking ? 1 - left * 0.5 : 1)
                    } else { ProgressView() }
                }
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(TA.line))
                .accessibilityLabel(L("بوستر الفيلم المطلوب", "The film's poster"))
            ProgressStrip(value: left).padding(.horizontal, 6)
            if let round {
                GlassGroup(spacing: 8) { VStack(spacing: 10) { ForEach(round.options) { option($0, round) } } }
            }
        }
    }
    private func option(_ movie: Movie, _ round: GuessRound) -> some View {
        let done = phase == .shown, right = movie.id == round.answer.id
        return Button { answer(movie.id) } label: {
            HStack {
                Text(movie.name).font(.ta(.callout, .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 6)
                if done, right { Image(systemName: "checkmark.circle.fill") } else if picked == movie.id { Image(systemName: "xmark.circle.fill") }
            }
            .padding(.horizontal, 18).frame(maxWidth: .infinity, minHeight: 50)
            .glass(Capsule(), tint: done && right ? .green.opacity(0.5) : picked == movie.id ? TA.live.opacity(0.5) : nil, interactive: true)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).disabled(phase != .asking)
    }

    private var result: some View {
        VStack(spacing: 14) {
            Image(systemName: "trophy.fill").font(.system(size: 54)).foregroundStyle(TA.star).padding(.top, 40)
            Text(score, format: .number).font(.system(size: 64, weight: .black, design: .rounded))
            best
            Button { begin() } label: { PrimaryLabel(title: L("مرة ثانية", "Play again"), icon: "arrow.clockwise") }.buttonStyle(.plain)
        }
        .padding(24).frame(maxWidth: .infinity).glassCard(30)
    }

    private func begin() {
        (score, lives, used) = (0, 3, [])
        next()
    }
    private func next() {
        game?.cancel()
        phase = .loading; poster = nil; picked = nil; left = 1
        game = Task {
            for _ in 0..<8 {
                guard let dealt = GuessRound.deal(app.movies.snapshot.items, excluding: used) else { break }
                used.insert(dealt.answer.id)
                guard let link = dealt.answer.poster, let url = URL(string: link), let image = await ImageLoader.shared.image(url, maxPixel: 700) else { continue }
                guard !Task.isCancelled else { return }
                round = dealt; poster = image; phase = .asking
                while left > 0 {
                    try? await Task.sleep(for: .milliseconds(100))
                    if Task.isCancelled { return }
                    withAnimation(.linear(duration: 0.1)) { left = max(0, left - 0.1 / 15) }
                }
                answer(nil)
                return
            }
            if !Task.isCancelled { finish() }
        }
    }
    private func answer(_ id: Int?) {
        guard phase == .asking, let round else { return }
        game?.cancel()
        picked = id
        withAnimation(.smooth) {
            if id == round.answer.id { score += GuessRound.points(left: left) } else { lives -= 1 }
            phase = .shown
        }
        game = Task {
            try? await Task.sleep(for: .seconds(1.8))
            if !Task.isCancelled { lives > 0 ? next() : finish() }
        }
    }
    private func finish() { app.guessed(score); withAnimation(.smooth) { phase = .over } }
}

// MARK: Moments

struct MomentsView: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if app.user.moments.isEmpty {
                    EmptyNote(icon: "bookmark", title: L("ما عندك لحظات محفوظة", "No saved moments yet"),
                              text: L("وأنت تشاهد فيلم أو حلقة، افتح قائمة النقاط الثلاث واختر «احفظ هذه اللحظة».", "While watching, open the three-dot menu and choose “Save this moment”.")).padding(.top, 90)
                }
                ForEach(app.user.moments) { moment in
                    HStack(spacing: 0) {
                        Button { player.play(moment.item, app: app, startAt: moment.at) } label: {
                            HStack(spacing: 14) {
                                Color.clear.frame(width: 112, height: 66).overlay { RemoteImage(link: moment.item.artwork) }
                                    .overlay { Image(systemName: "play.fill").shadow(radius: 6) }
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(moment.item.title).font(.ta(.callout, .semibold)).lineLimit(1)
                                    if !moment.item.subtitle.isEmpty { Text(moment.item.subtitle).font(.ta(.caption)).foregroundStyle(TA.muted).lineLimit(1) }
                                    Label { Text(clock(moment.at)).monospacedDigit() } icon: { Image(systemName: "bookmark.fill") }.font(.ta(.caption, .semibold)).foregroundStyle(TA.accent)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(10).contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        Button { withAnimation { app.removeMoment(moment.id) } } label: { Image(systemName: "trash").foregroundStyle(TA.muted).frame(width: 46, height: 56).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityLabel(L("حذف", "Delete"))
                    }
                    .glassCard(24, interactive: true)
                }
            }
            .padding(16)
        }
        .foregroundStyle(TA.text).screenBackground()
        .navigationTitle(L("لحظاتي", "My moments")).toolbarTitleDisplayMode(.inline)
    }
}

// MARK: App icon

enum AppIcon: String, CaseIterable, Identifiable {
    case crystal, night, silver, gold, rose, emerald
    var id: String { rawValue }
    /// Nil is the icon the app comes with.
    var file: String? { self == .crystal ? nil : "AppIcon-" + rawValue }
    var name: String {
        switch self {
        case .crystal: L("كريستال", "Crystal")
        case .night: L("ليل", "Night")
        case .silver: L("فضي", "Silver")
        case .gold: L("ذهبي", "Gold")
        case .rose: L("وردي", "Rose")
        case .emerald: L("زمردي", "Emerald")
        }
    }
}

struct IconPicker: View {
    @State private var current = UIApplication.shared.alternateIconName
    @State private var failed = false
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 16)], spacing: 20) {
                ForEach(AppIcon.allCases) { icon in
                    let on = icon.file == current
                    Button { Task { await use(icon) } } label: {
                        VStack(spacing: 9) {
                            Image("Icon-" + icon.rawValue).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                                .padding(6).glass(RoundedRectangle(cornerRadius: 28, style: .continuous), tint: on ? TA.accent.opacity(0.7) : nil, interactive: true)
                            Text(icon.name).font(.ta(.footnote, on ? .bold : .medium)).foregroundStyle(on ? TA.accent : TA.text)
                        }
                    }
                    .buttonStyle(PressStyle()).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(20)
            if failed { Text(L("ما قدرنا نبدّل الأيقونة. قد لا تسمح بها الشهادة اللي وقّعت بها التطبيق.", "The icon couldn't be changed. The certificate used to sign the app may not allow it.")).font(.ta(.footnote)).foregroundStyle(TA.star).multilineTextAlignment(.center).padding(.horizontal, 24) }
        }
        .screenBackground()
        .navigationTitle(L("أيقونة التطبيق", "App icon")).toolbarTitleDisplayMode(.inline)
    }
    private func use(_ icon: AppIcon) async {
        failed = false
        guard icon.file != current else { return }
        do { try await UIApplication.shared.setAlternateIconName(icon.file); current = icon.file } catch { failed = true }
    }
}
