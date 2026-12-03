import SwiftUI

struct DiscoverCopy {
    let isDemoSession: Bool

    var interestHint: String {
        isDemoSession ? "Saves a demo like. No message is sent." : "Sends a like. If you both like each other, you can chat."
    }

    var filteredEmptyMessage: String {
        isDemoSession
            ? "Try adjusting your preferences to see more fictional profiles in this demo."
            : "Try adjusting your age range, who you’d like to meet, or your search radius."
    }
}

private struct DiscoveryColumns: Equatable {
    static let margin: CGFloat = 24
    private static let minimumColumnWidth: CGFloat = 284
    let leadingWidth: CGFloat
    let spacing: CGFloat

    var portraitWidth: CGFloat { min(320, leadingWidth) }

    init?(viewport: GeometryProxy) {
        let contentWidth = viewport.size.width - 2 * Self.margin
        let gutter: CGFloat = 24
        guard contentWidth >= 2 * Self.minimumColumnWidth + gutter else { return nil }

        if #available(iOS 27.1, *),
           let hinge = viewport.reservedRegions(kind: .division, options: .includeInactive).first(where: {
               $0.frame.height > $0.frame.width && $0.frame.midX > 0 && $0.frame.midX < viewport.size.width
           }) {
            let leadingClearance = max(gutter / 2, hinge.margins.leading)
            let trailingClearance = max(gutter / 2, hinge.margins.trailing)
            leadingWidth = hinge.frame.minX - Self.margin - leadingClearance
            spacing = hinge.frame.width + leadingClearance + trailingClearance
            guard leadingWidth >= Self.minimumColumnWidth,
                  contentWidth - leadingWidth - spacing >= Self.minimumColumnWidth else { return nil }
        } else {
            leadingWidth = (contentWidth - gutter) / 2
            spacing = gutter
        }
    }
}

struct DiscoverView: View {
    var isActive = true
    @Environment(\.scenePhase) private var scenePhase
    @State private var advanceTask: Task<Void, Never>?
    @State private var advanceToken = UUID()
    @Environment(AppStore.self) private var store
    @Environment(\.kindredReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var columns: DiscoveryColumns?
    @State private var showPreferences = false
    @AccessibilityFocusState private var preferencesFocused: Bool
    @State private var selectedID: String?
    @State private var selectedPhoto = 0
    @State private var lastPassedID: String?
    @State private var transitionDirection: CGFloat = 1
    private var current: MemberProfile? { store.discoveryProfiles.first { $0.id == selectedID } ?? store.discoveryProfiles.first }
    private var copy: DiscoverCopy { DiscoverCopy(isDemoSession: store.isDemoSession) }
    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Color.clear.frame(height: 0).id("discoveryTop").accessibilityHidden(true)
                HStack {
                    Text("For you")
                        .font(.largeTitle.weight(.semibold))
                        .tracking(-1)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if !typeSize.isAccessibilitySize { BrandMark(size: 29) }
                }
                Button { showPreferences = true } label: {
                    Group {
                        if typeSize.isAccessibilitySize {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Discovery preferences").font(.headline)
                                Text(store.isDemoSession ? "Within \(store.state.discovery.radiusMiles) miles of \(store.discoverySearchLocation)" : "Within \(store.state.discovery.radiusMiles) miles")
                                Text("Ages \(store.state.discovery.dating.minimumAge)–\(store.state.discovery.dating.maximumAge)")
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            HStack(spacing: 8) {
                                Image(systemName: "slider.horizontal.3")
                                Text(store.isDemoSession ? "Within \(store.state.discovery.radiusMiles) miles of \(store.discoverySearchLocation)" : "Within \(store.state.discovery.radiusMiles) miles")
                                Text("·")
                                Text("Ages \(store.state.discovery.dating.minimumAge)–\(store.state.discovery.dating.maximumAge)")
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.down").font(.caption)
                            }
                        }
                    }.font(.caption.weight(.medium)).foregroundStyle(Color.muted).padding(.vertical, 13).padding(.horizontal, 15).background(Color.sand.opacity(0.7), in: RoundedRectangle(cornerRadius: 24))
                }.buttonStyle(.plain).accessibilityLabel("Discovery preferences").accessibilityIdentifier("discoveryPreferences").accessibilityFocused($preferencesFocused)
                if store.isPlus && !store.isDemoSession {
                    Label("Unlimited likes with Kindred Plus", systemImage: "heart")
                        .font(.footnote).foregroundStyle(Color.muted)
                } else if let remaining = store.likesRemaining {
                    Button { store.isShowingPlus = true } label: {
                        Text(remaining == 1 ? "1 like left" : "\(remaining) likes left")
                            .font(.footnote.weight(.medium))
                    }.buttonStyle(KindredPressStyle()).foregroundStyle(Color.plum)
                }
                if let profile = current {
                    introduction(profile)
                        .id(profile.id)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(x: transitionDirection * 20)))
                } else if store.isRefreshingDiscovery {
                    ProgressView("Finding introductions…").frame(maxWidth: .infinity)
                } else if let error = store.discoveryLoadError {
                    EmptyState(symbol: "wifi.exclamationmark", title: "Discover couldn’t load", message: error)
                    PrimaryButton(title: "Try again") {
                        Task {
                            if store.hasMoreDiscoveryProfiles { await store.loadMoreDiscovery() }
                            else { await store.refreshDiscovery() }
                        }
                    }
                } else if store.hasMoreDiscoveryProfiles {
                    PrimaryButton(title: "Find more introductions") { Task { await store.loadMoreDiscovery() } }
                        .accessibilityIdentifier("moreDiscoveryProfiles")
                } else {
                    switch store.discoveryEmptyReason {
                    case .paused:
                        EmptyState(symbol: "pause.circle", title: "A little breathing room", message: "Discovery is paused. Resume whenever you're ready.")
                        PrimaryButton(title: "Resume discovery") {
                            var privacy = store.state.privacy
                            privacy.discoveryPaused = false
                            if store.isDemoSession { store.updatePrivacy(privacy) }
                            else { Task { _ = await store.savePrivacyChanges(privacy) } }
                        }
                    case .filters:
                        EmptyState(symbol: "slider.horizontal.3", title: "No profiles match your preferences", message: copy.filteredEmptyMessage)
                        PrimaryButton(title: "Adjust preferences") { showPreferences = true }
                    case .seenEveryone:
                        EmptyState(symbol: "checkmark.circle", title: "You've seen everyone for now", message: store.isDemoSession ? "You've passed every available profile that fits your preferences. Revisit them or adjust your filters to explore further." : "There are no more profiles to browse with your current preferences.")
                        if store.isDemoSession || !store.state.passedIDs.isEmpty {
                            PrimaryButton(title: "Revisit passed profiles") { store.resetPasses(); lastPassedID = nil }
                        }
                        Button("Adjust preferences") { showPreferences = true }.frame(maxWidth: .infinity, minHeight: 44)
                    case .unavailable, nil:
                        EmptyState(symbol: "sparkles", title: "No profiles available", message: store.isDemoSession ? "There are no new introductions available in this demo session. Find your connections in Likes or Chats. Matched, unmatched and blocked members stay out of Discover." : "There are no introductions available yet.")
                    }
                }
                if store.isDemoSession { NoteCard(symbol: "sparkles", text: "Demo experience · Fictional members and activity. AI-generated portraits.") }
            }.padding(DiscoveryColumns.margin)
        }
            .onGeometryChange(for: DiscoveryColumns?.self) { DiscoveryColumns(viewport: $0) } action: { columns = $0 }
            .background(Color.paper).scrollEdgeEffectStyle(.hard, for: .bottom).modifier(StatusAreaProtection()).toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if current != nil || undoName != nil {
                    let panelSpacing: CGFloat = 8
                    DiscoveryActionBar(name: current?.name, isLiked: current.map { store.isLiked($0.id) } ?? false, interestHint: copy.interestHint, undoName: undoName,
                                       next: skip, interested: { if let id = current?.id { store.like(id) } }, undo: undoSkip)
                        .frame(maxWidth: columns?.portraitWidth)
                        .padding(.horizontal, 20)
                        .frame(width: columns.map { $0.leadingWidth + 2 * DiscoveryColumns.margin })
                        .padding(.vertical, panelSpacing)
                        .background(alignment: .bottom) {
                            VStack(spacing: 0) {
                                LinearGradient(
                                    colors: [Color.paper.opacity(0), Color.paper],
                                    startPoint: .top, endPoint: .bottom
                                )
                                .frame(height: 16)
                                Color.paper.frame(height: panelSpacing)
                            }
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .onAppear { selectedID = current?.id }
            .task(id: isActive && scenePhase == .active && !showPreferences) {
                if isActive && scenePhase == .active && !showPreferences { await store.refreshDiscovery() }
            }
            .refreshable { await store.refreshDiscovery() }
            .onChange(of: store.discoveryLikeAcknowledgement) { _, saved in
                if let saved { scheduleAdvance(afterLiking: saved.memberID) }
            }
            .onDisappear { cancelAdvance() }
            .onChange(of: scenePhase) { _, phase in if phase != .active { cancelAdvance() } }
            .onChange(of: isActive) { _, active in if !active { cancelAdvance() } }
            .onChange(of: showPreferences) { _, showing in if showing { cancelAdvance() } }
            .onChange(of: current?.id) { _, id in cancelAdvance(); selectedPhoto = 0; selectedID = id; proxy.scrollTo("discoveryTop", anchor: .top) }
            .onChange(of: store.state.discovery) { _, _ in lastPassedID = nil }
            .onChange(of: store.state.privacy.discoveryPaused) { _, _ in lastPassedID = nil }
            .sheet(isPresented: $showPreferences, onDismiss: { preferencesFocused = true }) { DiscoveryPreferencesView() }
        }
    }
    @ViewBuilder
    private func introduction(_ profile: MemberProfile) -> some View {
        if let columns {
            HStack(alignment: .top, spacing: columns.spacing) {
                portrait(for: profile, photoWidth: columns.portraitWidth)
                    .frame(width: columns.leadingWidth)
                profileDetails(profile)
            }
        } else {
            VStack(alignment: .leading, spacing: 18) {
                portrait(for: profile)
                profileDetails(profile)
            }
        }
    }

    private func portrait(for profile: MemberProfile, photoWidth: CGFloat? = nil) -> some View {
        DiscoveryPortrait(profile: profile, selectedPhoto: $selectedPhoto, isLiked: store.isLiked(profile.id),
                          next: skip, interested: { store.like(profile.id) }, photoWidth: photoWidth)
    }

    private func profileDetails(_ profile: MemberProfile) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if let prompt = profile.prompts.first(where: { !$0.answer.trimmed.isEmpty }) {
                PromptCard(prompt: prompt, memberID: profile.id)
            }
            ViewThatFits(in: .horizontal) {
                HStack {
                    if store.isDemoSession {
                        Label("Seventh-day Adventist", systemImage: "leaf")
                            .font(.footnote.weight(.medium)).foregroundStyle(Color.plum)
                    }
                    Spacer()
                    distanceLabel(for: profile)
                }
                VStack(alignment: .leading, spacing: 10) {
                    if store.isDemoSession {
                        Text("Seventh-day Adventist").font(.footnote).foregroundStyle(Color.plum)
                    }
                    distanceLabel(for: profile)
                }
            }
            DistancePreferencesSummary(profile: profile)
            Text(profile.bio).font(.body).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            if !profile.interests.isEmpty { InterestChips(interests: profile.interests) }
            NavigationLink { ProfileDetailView(memberID: profile.id, browsingPhoto: $selectedPhoto) } label: {
                HStack {
                    Text("Meet \(profile.name)").font(.headline)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                }.padding(.vertical, 12)
            }.simultaneousGesture(TapGesture().onEnded { cancelAdvance() }).accessibilityIdentifier("openProfile")
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func distanceLabel(for profile: MemberProfile) -> some View {
        Text("About \(profile.distanceMiles) mi from \(store.discoverySearchLocation)")
            .font(.caption).foregroundStyle(Color.muted)
    }

    private func cancelAdvance() {
        advanceToken = UUID()
        advanceTask?.cancel()
        advanceTask = nil
    }
    private func scheduleAdvance(afterLiking id: String) {
        guard isActive, scenePhase == .active, !showPreferences, current?.id == id,
              !store.isMatched(id) else { return }
        cancelAdvance()
        let token = advanceToken
        var delay = 900
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--slow-discovery-advance") { delay = 5000 }
        #endif
        advanceTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
            guard !Task.isCancelled, advanceToken == token, isActive, scenePhase == .active, !showPreferences,
                  current?.id == id, (!store.isDemoSession || store.isLiked(id)), !store.isMatched(id) else { return }
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.32)) {
                store.advancePastLikedMember(id)
                selectedID = nil
            }
        }
    }
    private var undoName: String? {
        guard let id = lastPassedID, store.state.passedIDs.contains(id) else { return nil }
        return store.member(id)?.name
    }
    private func skip() {
        cancelAdvance()
        guard let id = current?.id else { return }
        transitionDirection = 1
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.32)) {
            if store.pass(id) {
                lastPassedID = id; selectedID = nil; store.feedback = nil
                UIAccessibility.post(notification: .announcement, argument: current.map { "Next introduction, \($0.name)" } ?? "No more introductions. You can undo your last skip.")
            }
        }
    }
    private func undoSkip() {
        cancelAdvance()
        guard let id = lastPassedID else { return }
        transitionDirection = -1
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.32)) {
            if store.undoPass(id) {
                selectedPhoto = 0
                selectedID = id; lastPassedID = nil; store.feedback = nil
                UIAccessibility.post(notification: .announcement, argument: "Introduction restored")
            }
        }
    }
}

/// Reachable actions stay separate from the vertically scrolling profile.
private struct DiscoveryActionBar: View {
    @Environment(\.kindredReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .headline) private var interestSymbolWidth: CGFloat = 20
    let name: String?
    let isLiked: Bool
    let interestHint: String
    let undoName: String?
    let next: () -> Void
    let interested: () -> Void
    let undo: () -> Void

    var body: some View {
        Group {
            if let name {
                ViewThatFits(in: .horizontal) {
                    if !typeSize.isAccessibilitySize {
                        HStack(spacing: 8) {
                            nextButton(name: name, compact: true)
                            interestButton(name: name, compact: true)
                            undoSlot(compact: true)
                        }.fixedSize(horizontal: true, vertical: false)
                    }
                    VStack(spacing: 8) {
                        HStack(spacing: 8) {
                            nextButton(name: name, compact: false)
                            undoSlot(compact: true)
                        }
                        interestButton(name: name, compact: false)
                    }
                }
            } else if let undoName {
                undoButton(name: undoName, compact: false)
            }
        }.frame(maxWidth: .infinity).padding(typeSize.isAccessibilitySize ? 8 : 5)
            .glassEffect(.regular.tint(Color.paper.opacity(0.65)), in: RoundedRectangle(cornerRadius: 26))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("discoveryActionPanel")
    }

    private func nextButton(name: String, compact: Bool) -> some View {
        Button(action: next) {
            HStack(spacing: 8) {
                Text("Next")
                Image(systemName: "arrow.right").font(.subheadline.weight(.medium))
            }.font(typeSize.isAccessibilitySize ? .headline : .subheadline.weight(.semibold))
                .frame(minWidth: compact ? 84 : 0, maxWidth: compact ? nil : .infinity, minHeight: typeSize.isAccessibilitySize ? 54 : 48)
                .contentShape(Capsule())
        }.buttonStyle(KindredPressStyle(preservesDisabledAppearance: true)).foregroundStyle(Color.ink)
            .accessibilityLabel("Next introduction, skip \(name)")
            .accessibilityHint("You can undo this skip.").accessibilityIdentifier("passProfile")
    }

    private func interestButton(name: String, compact: Bool) -> some View {
        Button(action: interested) {
            ZStack {
                // Reserve both labels so saving interest cannot move Next.
                interestLabel(saved: false).hidden().accessibilityHidden(true)
                interestLabel(saved: true).hidden().accessibilityHidden(true)
                interestLabel(saved: isLiked)
            }.font(typeSize.isAccessibilitySize ? .headline : .subheadline.weight(.semibold)).fixedSize(horizontal: compact, vertical: true)
                .padding(.horizontal, 16).frame(maxWidth: compact ? nil : .infinity, minHeight: typeSize.isAccessibilitySize ? 54 : 48)
                .foregroundStyle(Color.onPlum).background(Color.plum, in: Capsule()).contentShape(Capsule())
        }.buttonStyle(KindredPressStyle(preservesDisabledAppearance: true)).disabled(isLiked)
            .accessibilityLabel(isLiked ? "Interest saved for \(name)" : "I'm interested in \(name)")
            .accessibilityHint(isLiked ? "Saved in your Likes tab." : interestHint)
            .accessibilityIdentifier("likeProfile")
            .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: isLiked)
    }

    private func interestLabel(saved: Bool) -> some View {
        HStack(spacing: 9) {
            if !typeSize.isAccessibilitySize {
                Image(systemName: saved ? "checkmark" : "sparkles")
                    .frame(width: interestSymbolWidth)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            }
            Text(saved ? "Interest saved" : "I'm interested")
        }
    }

    private func undoSlot(compact: Bool) -> some View {
        // Keep the slot's geometry even when there is no skip to undo. The
        // invisible placeholder is neither interactive nor exposed to VoiceOver.
        Group {
            if compact {
                Color.clear.frame(width: 44, height: 44)
            } else {
                Label("Undo skip", systemImage: "arrow.uturn.backward")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 44).hidden()
            }
        }.accessibilityHidden(true)
            .overlay {
                if let undoName { undoButton(name: undoName, compact: compact) }
            }
    }

    private func undoButton(name: String, compact: Bool) -> some View {
        Button(action: undo) {
            Group {
                if compact { Image(systemName: "arrow.uturn.backward") }
                else { Label("Undo skip", systemImage: "arrow.uturn.backward") }
            }.font(.subheadline.weight(.medium))
                .frame(width: compact ? 44 : nil)
                .frame(maxWidth: compact ? nil : .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }.buttonStyle(KindredPressStyle(preservesDisabledAppearance: true)).foregroundStyle(Color.plum)
            .accessibilityLabel("Undo skip of \(name)")
            .accessibilityHint("Restores the last introduction you skipped.")
            .accessibilityIdentifier("undoPass")
    }
}

struct PromptCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.kindredReduceMotion) private var reduceMotion
    let prompt: ProfilePrompt
    let memberID: String
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(prompt.question).font(.subheadline.weight(.medium)).foregroundStyle(Color.plum).accessibilityAddTraits(.isHeader)
            Text(prompt.answer).font(.title3.weight(.medium)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            if memberID != "me" {
                HStack {
                    Spacer()
                    Button { store.like(memberID, promptID: prompt.id) } label: {
                        Label(store.isPromptLiked(prompt.id, memberID: memberID) ? "Answer saved" : "Like this answer", systemImage: store.isPromptLiked(prompt.id, memberID: memberID) ? "checkmark" : "sparkles")
                            .font(.caption.weight(.semibold)).padding(.horizontal, 15).frame(minHeight: 44).background(Color.surface, in: Capsule())
                    }.buttonStyle(KindredPressStyle(preservesDisabledAppearance: true)).foregroundStyle(Color.plum)
                        .disabled(store.isPromptLiked(prompt.id, memberID: memberID))
                        .accessibilityIdentifier("promptLike-\(memberID)-\(prompt.id)")
                        .accessibilityHint(store.isPromptLiked(prompt.id, memberID: memberID) ? "Saved in Your likes." : "Saves interest in this person's answer. No message is sent.")
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: store.isPromptLiked(prompt.id, memberID: memberID))
                        .accessibilityLabel("\(store.isPromptLiked(prompt.id, memberID: memberID) ? "Saved" : "Like") answer to \(prompt.question)")
                        .accessibilityValue("\(store.member(memberID)?.name ?? "This person")’s answer")
                }
            }
        }.padding(24).frame(maxWidth: .infinity, alignment: .leading).background(Color.sand, in: RoundedRectangle(cornerRadius: 24))
    }
}
struct ProfileDetailView: View {
    @Environment(AppStore.self) private var store
    let memberID: String
    var savedTarget: SavedInterestTarget?
    @State private var didOpenTarget = false
    var browsingPhoto: Binding<Int>?
    @State private var detailPhoto = 0
    var body: some View {
        Group {
            if let profile = store.member(memberID) {
                ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        PhotoGallery(profile: profile, selection: browsingPhoto ?? $detailPhoto)
                        if memberID == "me" { Overline(text: "Your public profile preview") }
                        if !profile.bio.trimmed.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Overline(text: "A little about me")
                            Text(profile.bio).font(.title3).lineSpacing(5)
                        }
                        }
                        Label(profile.intention.rawValue, systemImage: "heart.text.clipboard").font(.headline).foregroundStyle(Color.plum)
                        DistancePreferencesSummary(profile: profile)
                        if !profile.interests.isEmpty { InterestChips(interests: profile.interests) }
                        if let first = profile.prompts.first(where: { !$0.answer.trimmed.isEmpty }) { PromptCard(prompt: first, memberID: memberID).id(SavedInterestTarget.answer(first.id)) }
                        if !profile.faith.meaning.trimmed.isEmpty || profile.faith.sabbath != .shareLater || profile.faith.food != .privateChoice {
                        VStack(alignment: .leading, spacing: 18) {
                            Overline(text: "Faith in everyday life")
                            if !profile.faith.meaning.trimmed.isEmpty { Text(profile.faith.meaning).font(.body).lineSpacing(4) }
                            if profile.faith.sabbath != .shareLater { Label(profile.faith.sabbath.rawValue, systemImage: "sun.horizon").font(.subheadline) }
                            if profile.faith.food != .privateChoice { Label(profile.faith.food.rawValue, systemImage: "leaf").font(.subheadline) }
                            Text(store.isDemoSession ? "Seventh-day Adventist · Shared values, never a score" : "Shared values, never a score").font(.caption).foregroundStyle(Color.muted)
                        }.padding(24).background(Color.surface, in: RoundedRectangle(cornerRadius: 24))
                        }
                        if profile.photos.count > 1 {
                            VStack(alignment: .leading, spacing: 8) {
                                PhotoView(photo: profile.photos[1]).frame(height: 320).clipShape(RoundedRectangle(cornerRadius: 24))
                                Text(profile.photos[1].caption).font(.caption).foregroundStyle(Color.muted)
                                if memberID != "me" {
                                    HStack { Spacer(minLength: 0); PhotoInterestButton(profile: profile, photo: profile.photos[1], location: "story") }
                                }
                            }
                        }
                        ForEach(profile.prompts.filter { !$0.answer.trimmed.isEmpty }.dropFirst()) { PromptCard(prompt: $0, memberID: memberID).id(SavedInterestTarget.answer($0.id)) }
                        if memberID != "me" {
                            PrimaryButton(title: store.isLiked(memberID) ? "Interest saved" : "I'm interested", symbol: store.isLiked(memberID) ? "checkmark" : "sparkles", isSaved: store.isLiked(memberID)) { store.like(memberID) }.disabled(store.isLiked(memberID)).accessibilityIdentifier("detailLike")
                            NoteCard(symbol: "shield", text: store.isDemoSession ? "Trust your pace. Report or block anytime from the safety menu above. Reports are only saved locally in this prototype." : "Report or block this profile from the safety menu.")
                        }
                    }.padding(24)
                }.accessibilityIdentifier("memberProfileScroll")
                    .onAppear {
                        guard let savedTarget, !didOpenTarget else { return }
                        didOpenTarget = true
                        switch savedTarget {
                        case .photo(let id):
                            detailPhoto = profile.photos.firstIndex { $0.id == id } ?? 0
                        case .answer:
                            proxy.scrollTo(savedTarget, anchor: .top)
                        }
                    }
                }
            } else {
                EmptyState(symbol: "hand.raised", title: "Profile unavailable", message: "This profile has been blocked. You can manage blocked profiles in You → Safety.")
            }
        }.background(Color.paper).navigationTitle(memberID == "me" ? "Your story" : store.member(memberID)?.name ?? "Profile").navigationBarTitleDisplayMode(.inline)
            .toolbar { if memberID != "me", store.member(memberID) != nil { ToolbarItem(placement: .topBarTrailing) { SafetyMenu(memberID: memberID) } } }
    }
}
struct SafetyMenu: View {
    @Environment(AppStore.self) private var store
    let memberID: String
    @State private var report = false
    @State private var confirmBlock = false
    @State private var unmatchID: String?
    var body: some View {
        Menu {
            if store.isMatched(memberID) {
                Button("Unmatch", systemImage: "person.crop.circle.badge.minus", role: .destructive) { unmatchID = memberID }
            }
            Button("Report profile", systemImage: "flag") { report = true }
            Button("Block profile", systemImage: "hand.raised", role: .destructive) { confirmBlock = true }
        } label: { Image(systemName: "ellipsis").frame(minWidth: 44, minHeight: 44) }.accessibilityLabel("Profile safety options")
            .modifier(UnmatchConfirmation(memberID: $unmatchID))
            .sheet(isPresented: $report) { ReportView(memberID: memberID) }
            .confirmationDialog("Block \(store.member(memberID)?.name ?? "this profile")?", isPresented: $confirmBlock, titleVisibility: .visible) {
                Button("Block profile", role: .destructive) {
                    if store.isDemoSession { store.block(memberID) }
                    else { Task { await store.blockAccountMember(memberID) } }
                }
            } message: {
                Text(store.isDemoSession ? "Their profile, likes, and conversations will be removed from this demo session. Unblocking won't restore old messages." : "You won’t see each other in Discover. You can unblock them in Safety & support.")
            }
    }
}
struct ReportView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let memberID: String
    @State private var reason = ReportReason.inappropriate
    @State private var details = ""
    @State private var saved = false
    @State private var submitting = false
    @State private var submissionError: String?
    var body: some View {
        NavigationStack {
            Form {
                Section { Text("Your comfort matters.").font(.title2.weight(.semibold)); Text(store.isDemoSession ? "This report is stored only in memory. It is not sent to a moderation team or reviewed." : "Your report goes to Kindred. The member you report cannot see it.").foregroundStyle(Color.muted) }
                Section("What happened?") {
                    Picker("Reason", selection: $reason) { ForEach(ReportReason.allCases) { Text($0.rawValue).tag($0) } }
                    TextField("Optional details (up to 1,000 characters)", text: $details, axis: .vertical).lineLimit(4...8)
                }
                Button(store.isDemoSession ? "Save demo report" : submitting ? "Submitting…" : "Submit report") {
                    if store.isDemoSession {
                        saved = store.report(memberID, reason: reason, details: details)
                    } else {
                        submitting = true
                        submissionError = nil
                        Task {
                            saved = await store.submitLiveReport(memberID, reason: reason, details: details)
                            if !saved {
                                submissionError = store.errorMessage ?? "Kindred couldn’t submit this report. Please try again."
                                store.errorMessage = nil
                            }
                            submitting = false
                        }
                    }
                }.disabled(details.count > 1000 || submitting)
                if let submissionError { Text(submissionError).foregroundStyle(Color.plum) }
            }.disabled(submitting).interactiveDismissDisabled(submitting).navigationTitle("Report profile")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(submitting) } }
                .alert(store.isDemoSession ? "Saved on this device" : "Report submitted", isPresented: $saved) {
                    Button("Done") { dismiss() }
                } message: {
                    Text(store.isDemoSession ? "No report was transmitted. For immediate safety, you can also block this demo profile." : "Kindred received your report. You can also block this profile from the safety menu.")
                }
        }
    }
}

struct UnmatchConfirmation: ViewModifier {
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize
    @Binding var memberID: String?

    private var title: String {
        "Unmatch with \(memberID.flatMap { store.member($0)?.name } ?? "this person")?"
    }

    private var message: String {
        store.isDemoSession
            ? "This removes your connection, saved interest, and chat, including messages and your draft. You won’t see each other in Discover for the rest of this demo."
            : "This ends the connection for both of you. The chat and saved interest will no longer be available, and you won’t see each other in Discover."
    }

    func body(content: Content) -> some View {
        let presented = Binding(get: { memberID != nil }, set: { if !$0 { memberID = nil } })
        if textSize.isAccessibilitySize {
            content.sheet(isPresented: presented) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("unmatchConfirmationTitle")
                        Text(message).foregroundStyle(Color.muted)
                        Button("Keep connection") { memberID = nil }
                            .frame(maxWidth: .infinity, minHeight: 44)
                        Button("Unmatch", role: .destructive, action: confirm)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }.padding(24).foregroundStyle(Color.ink)
                }
                .presentationBackground(Color.paper)
                .presentationDragIndicator(.visible)
            }
        } else {
            content.alert(title, isPresented: presented) {
                Button("Unmatch", role: .destructive, action: confirm)
                Button("Keep connection", role: .cancel) { memberID = nil }
            } message: { Text(message) }
        }
    }

    private func confirm() {
        guard let id = memberID else { return }
        memberID = nil
        if store.isDemoSession { store.unmatch(id) }
        else { Task { await store.endLiveConnection(id) } }
    }
}
