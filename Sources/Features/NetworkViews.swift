import SwiftUI

/// The large beIN, OSN and Sky Sports buttons. Only networks found in the subscription appear.
struct NetworkShelf: View {
    @Environment(AppModel.self) private var app
    @State private var sections: [Network: [Channel]] = [:]

    var body: some View {
        // The container stays even when empty, because the task that fills it is attached here.
        VStack(spacing: 0) {
            if !sections.isEmpty {
                GlassGroup(spacing: 10) {
                    HStack(spacing: 11) {
                        ForEach(Network.allCases.filter { sections[$0] != nil }) { network in
                            NavigationLink(value: network) { card(network, sections[network] ?? []) }.buttonStyle(PressStyle())
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .frame(maxWidth: .infinity)
        .task(id: app.live.snapshot.items.count) {
            let live = app.live.snapshot
            sections = await Task.detached(priority: .userInitiated) { Network.sections(live) }.value
        }
    }

    private func card(_ network: Network, _ channels: [Channel]) -> some View {
        VStack(spacing: 8) {
            NetworkLogo(network: network, links: Network.logos(channels)).frame(height: 58)
            Text(network.title).font(.ta(.subheadline, .bold)).lineLimit(1).minimumScaleFactor(0.8)
            Text(L("\(channels.count) قناة", "\(channels.count) channels")).font(.ta(.caption)).foregroundStyle(TA.muted).lineLimit(1)
        }
        .foregroundStyle(TA.text).padding(.vertical, 14).padding(.horizontal, 8).frame(maxWidth: .infinity)
        .glassCard(26, interactive: true).contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The logo the subscription supplies for the network's channels, or the name when there is none.
struct NetworkLogo: View {
    let network: Network
    let links: [String]
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            if let image { Image(uiImage: image).renderingMode(.original).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)) } else {
                Text(network.title).font(.ta(.title2, .bold)).lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(TA.accent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: links) {
            for link in links {
                guard let url = URL(string: link), let loaded = await ImageLoader.shared.image(url, maxPixel: 400) else { continue }
                if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { image = loaded } }
                return
            }
        }
        .accessibilityHidden(true)
    }
}

struct NetworkView: View {
    let network: Network
    @Environment(AppModel.self) private var app
    @Environment(PlayerSession.self) private var player
    @State private var channels: [Channel]?
    @State private var quality: Quality?

    var body: some View {
        let all = channels ?? []
        let qualities = Quality.allCases.filter { q in all.contains { Quality(Network.words($0.name)) == q } }
        let shown = quality.map { q in all.filter { Quality(Network.words($0.name)) == q } } ?? all
        ScrollView {
            LazyVStack(spacing: 10) {
                NetworkLogo(network: network, links: Network.logos(all)).frame(height: 96).padding(.vertical, 10)
                if qualities.count > 1 {
                    GlassGroup(spacing: 6) {
                        HStack(spacing: 8) {
                            Chip(title: L("الكل", "All"), selected: quality == nil) { withAnimation(.smooth) { quality = nil } }
                            ForEach(qualities, id: \.self) { q in Chip(title: q.title, selected: quality == q) { withAnimation(.smooth) { quality = q } } }
                        }
                    }
                    .padding(.bottom, 6)
                }
                if channels == nil { ProgressView().padding(.top, 60) } else if all.isEmpty { EmptyNote(icon: "tv", title: L("لا توجد قنوات هنا", "No channels here")) }
                ForEach(shown) { channel in
                    ChannelRow(channel: channel) { player.play(channel.playItem, queue: shown.map(\.playItem), app: app) }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
        }
        .screenBackground()
        .navigationTitle(network.title).toolbarTitleDisplayMode(.inline)
        .task(id: app.live.snapshot.items.count) {
            let live = app.live.snapshot, network = network
            channels = await Task.detached(priority: .userInitiated) { Network.sections(live)[network] ?? [] }.value
        }
    }
}
