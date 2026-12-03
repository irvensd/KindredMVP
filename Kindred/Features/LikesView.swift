import SwiftUI

struct LikesView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    let isActive: Bool
    @State private var isVisible = false
    @State private var refreshID = 0
    @State private var showingIncoming = true
    @State private var unmatchID: String?
    private var profiles: [MemberProfile] {
        if !showingIncoming { return store.outgoingProfiles }
        let candidates = store.isDemoSession ? store.incomingProfiles : store.state.matches.compactMap { store.member($0.memberID) }
        return candidates.filter { store.isMatched($0.id) }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Likes")
                    .font(.largeTitle.weight(.semibold))
                    .tracking(-1)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("likesTitle")
                #if DEBUG
                if store.isDemoSession && ProcessInfo.processInfo.arguments.contains("--test-plus-expiration") {
                    Button("Simulate Plus expiration") { store.demoPlusEnabled = false }
                }
                #endif
                if let error = store.activityLoadError {
                    NoteCard(symbol: "wifi.exclamationmark", text: error)
                    Button("Refresh likes") { Task { await store.refreshActivity() } }
                }
                Picker("Likes", selection: $showingIncoming) {
                    Text("Liked you").tag(true)
                    Text("Your likes").tag(false)
                }.pickerStyle(.segmented).accessibilityIdentifier("likesSegment")
                if showingIncoming {
                    IncomingLikesSection(request: IncomingLikesRequest(
                        active: isActive && isVisible && scenePhase == .active,
                        plus: store.isPlus, count: store.incomingActivityCount,
                        refreshID: refreshID
                    ), retry: { refreshID += 1 })
                }
                if profiles.isEmpty && !showingIncoming {
                    EmptyState(symbol: "heart", title: "Someone will catch your eye", message: "A photo, an answer, a little shared feeling. Save what catches your eye in Discover.")
                } else {
                    ForEach([true, false], id: \.self) { matched in
                        let members = profiles.filter { store.isMatched($0.id) == matched }
                        if !members.isEmpty {
                            Text(matched ? "Mutual connections" : "Interest sent")
                                .font(.headline).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                    ForEach(members) { profile in
                        let details = showingIncoming ? [] : store.savedInterests(for: profile.id)
                        VStack(alignment: .leading, spacing: 0) {
                            NavigationLink { ProfileDetailView(memberID: profile.id) } label: {
                                let layout = dynamicTypeSize.isAccessibilitySize
                                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                                    : AnyLayout(HStackLayout(spacing: 14))
                                layout {
                                    if details.isEmpty {
                                        PhotoView(photo: profile.photos.first).frame(width: 110, height: 145)
                                            .clipShape(RoundedRectangle(cornerRadius: 20))
                                    } else {
                                        Avatar(profile: profile, size: 48)
                                    }
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text("\(profile.name), \(profile.age)").font(.title2.weight(.semibold))
                                        if details.isEmpty {
                                            Text(profile.city).font(.subheadline).foregroundStyle(Color.muted)
                                        }
                                    }
                                    if !dynamicTypeSize.isAccessibilitySize {
                                        Spacer(minLength: 0)
                                        Image(systemName: "arrow.up.right").accessibilityHidden(true)
                                    }
                                }.foregroundStyle(Color.ink).contentShape(Rectangle())
                            }.buttonStyle(KindredPressStyle())
                            if !details.isEmpty {
                                ForEach(details) { detail in
                                    NavigationLink {
                                        ProfileDetailView(memberID: profile.id, savedTarget: detail.target)
                                    } label: {
                                        HStack {
                                            SavedInterestDetail(detail: detail, leadsWithContent: true)
                                            Image(systemName: "chevron.right")
                                                .font(.caption).foregroundStyle(Color.muted)
                                                .accessibilityHidden(true)
                                        }.frame(minHeight: 44).contentShape(Rectangle())
                                    }
                                    .buttonStyle(KindredPressStyle())
                                    .accessibilityHint(detail.photo == nil ? "Opens this answer in the profile" : "Opens this photo in the profile")
                                    .padding(.top, 12)
                                }
                                Text(profile.city).font(.subheadline).foregroundStyle(Color.muted).padding(.top, 12)
                            }
                            Divider().padding(.vertical, 18)
                            if store.isMatched(profile.id) && dynamicTypeSize.isAccessibilitySize {
                                unmatchButton(profile)
                                    .padding(.bottom, 12)
                            }
                            if matched, let conversation = store.conversations.first(where: { $0.memberID == profile.id }) {
                                NavigationLink { ConversationView(conversationID: conversation.id) } label: {
                                    Label(conversation.messages.isEmpty ? "Say hello" : "Open chat", systemImage: "bubble.left")
                                        .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                                }.buttonStyle(.borderedProminent).tint(Color.plum).foregroundStyle(Color.onPlum)
                                    .accessibilityLabel(conversation.messages.isEmpty ? "Say hello to \(profile.name)" : "Open chat with \(profile.name)")
                                    .accessibilityIdentifier("sayHello-\(profile.id)")
                            }
                            if !showingIncoming {
                                Button("Remove interest") { store.removeLike(profile.id) }
                                    .font(.footnote).foregroundStyle(Color.muted).buttonStyle(KindredPressStyle())
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .accessibilityLabel("Remove interest for \(profile.name)")
                                    .accessibilityIdentifier("removeLike-\(profile.id)")
                                    .padding(.top, store.isMatched(profile.id) ? 8 : 0)
                                Text(store.isMatched(profile.id) ? "Removes your saved interest, including photo and answer likes. Your connection and chat stay." : "Removes your saved interest in this person.")
                                    .font(.caption).foregroundStyle(Color.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if store.isMatched(profile.id) && !dynamicTypeSize.isAccessibilitySize {
                                unmatchButton(profile)
                            }
                        }.padding(18).background(Color.surface, in: RoundedRectangle(cornerRadius: 26))
                    }
                        }
                    }
                }
                if store.isDemoSession { NoteCard(symbol: "sparkles", text: showingIncoming ? "Demo likes · Liking back opens a local chat. No notifications are sent." : "Demo likes reset on relaunch. Removing interest keeps your connection and chat.") }
            }.padding(24)
        }.modifier(UnmatchConfirmation(memberID: $unmatchID))
            .refreshable {
                await store.refreshActivity()
                refreshID += 1
            }
            .onAppear { refreshID += 1; isVisible = true }
            .onDisappear { isVisible = false }
            .onChange(of: isActive) { _, active in if active { refreshID += 1 } }
            .onChange(of: scenePhase) { _, phase in if phase == .active { refreshID += 1 } }
            .onChange(of: store.unseenLikesCount) { previous, current in
                if current > previous { refreshID += 1 }
            }
            .background(Color.paper).scrollEdgeEffectStyle(.hard, for: .bottom).modifier(StatusAreaProtection()).toolbar(.hidden, for: .navigationBar)
    }
    private func unmatchButton(_ profile: MemberProfile) -> some View {
        Button(role: .destructive) { unmatchID = profile.id } label: {
            Text("Unmatch").font(.footnote)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("Unmatch with \(profile.name)")
        .accessibilityIdentifier("unmatch-\(profile.id)")
    }

}

private struct IncomingLikesRequest: Hashable {
    let active: Bool
    let plus: Bool
    let count: Int?
    let refreshID: Int
}

private struct IncomingLikesSection: View {
    let request: IncomingLikesRequest
    let retry: () -> Void
    @State private var loaded: (request: IncomingLikesRequest, revision: Int)?

    private var revisionToAcknowledge: Int? {
        request.active && loaded?.request == request ? loaded?.revision : nil
    }
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 14), count: textSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let error = store.incomingLikesError {
                Text(error).foregroundStyle(Color.muted)
                Button("Refresh incoming likes", action: retry)
            } else if let count = store.pendingIncomingCount {
                if count > 0 {
                    Text(count == 1 ? "1 person likes you" : "\(count) people like you")
                        .font(.headline).accessibilityAddTraits(.isHeader)
                        .modifier(AcknowledgeVisibleLikes(revision: store.isPlus ? nil : revisionToAcknowledge))
                    if store.isPlus {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(store.pendingIncomingProfiles) { profile in
                                card(profile)
                                    .modifier(AcknowledgeVisibleLikes(revision: revisionToAcknowledge))
                            }
                        }
                    } else {
                        PrimaryButton(title: "See who likes you with Plus", symbol: textSize.isAccessibilitySize ? nil : "heart") {
                            store.isShowingPlus = true
                        }
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(0..<min(count, 4), id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 20).fill(Color.sand).frame(height: 128)
                                    .overlay {
                                        Image(systemName: "person.fill").font(.largeTitle)
                                            .accessibilityHidden(true)
                                            .foregroundStyle(Color.plum.opacity(0.55)).blur(radius: 9)
                                    }
                            }
                        }.accessibilityHidden(true)
                    }
                } else {
                    Text("You haven’t received any new likes yet.").foregroundStyle(Color.muted)
                }
            } else {
                ProgressView("Loading incoming likes…")
            }
        }
        .task(id: request) { await load() }
    }

    private func load() async {
        loaded = nil
        guard request.active, !store.isDemoSession else { return }
        let revision = await store.refreshIncomingLikes()
        guard !Task.isCancelled, let revision else { return }
        loaded = (request, revision)
    }

    private func card(_ profile: MemberProfile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink { ProfileDetailView(memberID: profile.id) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    PhotoView(photo: profile.photos.first)
                        .aspectRatio(3.0 / 4.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .frame(maxWidth: textSize.isAccessibilitySize ? 120 : .infinity, alignment: .leading)
                        .accessibilityHidden(true)
                    Text("\(profile.name), \(profile.age)").font(.headline).foregroundStyle(Color.ink)
                }
                .contentShape(Rectangle())
            }.buttonStyle(KindredPressStyle())
            Button { store.like(profile.id) } label: {
                Text("Like back")
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .frame(minHeight: 44)
                    .foregroundStyle(Color.onPlum)
                    .background(Color.plum, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(KindredPressStyle())
            .accessibilityLabel("Like back \(profile.name)")
            Button("Pass") { Task { await store.passIncomingLike(profile.id) } }
                .frame(minHeight: 44).accessibilityLabel("Pass on \(profile.name)")
        }.frame(maxWidth: .infinity, alignment: .leading)
            .padding(12).background(Color.surface, in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct AcknowledgeVisibleLikes: ViewModifier {
    let revision: Int?
    @Environment(AppStore.self) private var store
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .onScrollVisibilityChange(threshold: 0.1) { visible = $0 }
            .task(id: visible ? revision : nil) {
                guard visible, let revision else { return }
                await store.markIncomingLikesSeen(afterDisplaying: revision)
            }
    }
}
