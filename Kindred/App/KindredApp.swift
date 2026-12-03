import SwiftUI

@main
struct KindredApp: App {
    @State private var store: AppStore = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--locked-likes-demo") {
            let store = AppStore()
            store.demoPlusEnabled = false
            if ProcessInfo.processInfo.arguments.contains("--exhausted-free-likes-demo") {
                store.exhaustDemoFreeLikes()
            }
            if ProcessInfo.processInfo.arguments.contains("--pending-plus-demo"),
               let id = ProcessInfo.processInfo.environment["KINDRED_TEST_PLUS_ACCOUNT"].flatMap(UUID.init(uuidString:)) {
                store.restoreDemoPlusActivation(for: id)
            }
            return store
        }
        if ProcessInfo.processInfo.arguments.contains("--free-like-limit-demo") {
            var state = DemoData.snapshot(now: Date())
            let template = DemoData.people[0]
            state.members = (1...13).map { index in
                DemoData.member(id: "quota-\(index)", name: "Member \(index)", age: template.age,
                                gender: template.gender, city: template.city, miles: 0,
                                job: template.occupation, image: "amara", bio: template.bio,
                                interests: template.interests, answers: template.prompts.map(\.answer))
            }
            state.likes = []
            state.matches = []
            state.conversations = []
            let store = AppStore(repository: InMemoryKindredRepository(state: state))
            store.demoPlusEnabled = false
            return store
        }
        if ProcessInfo.processInfo.arguments.contains("--pending-interest-demo") {
            var state = DemoData.snapshot(now: Date())
            state.likes = []; state.matches = []; state.discovery.radiusMiles = 250
            return AppStore(repository: InMemoryKindredRepository(state: state))
        }
        #endif
        let process = ProcessInfo.processInfo
        if !process.arguments.contains("--uitesting") || process.arguments.contains("--expanded-demo") {
            let persistLogin = !process.arguments.contains("--demo") && !process.arguments.contains("--uitesting")
                && process.environment["XCTestConfigurationFilePath"] == nil
            let store = AppStore(repository: InMemoryKindredRepository(state: DemoData.expandedSnapshot(now: Date())),
                                 persistLogin: persistLogin)
            store.demoPlusEnabled = process.arguments.contains("--uitesting")
            return store
        }
        return AppStore()
    }()
    var body: some Scene {
        WindowGroup {
            RootView().environment(store).tint(Color.plum).modifier(PrototypeAccessibilityChecks())
                .task {
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("--demo") { store.hasCompletedOnboarding = true }
                    #endif
                }
        }
    }
}
struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.kindredReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var recoveryLink: URL?

    var body: some View {
        @Bindable var store = store
        Group {
            if let recoveryLink {
                PasswordRecoveryView(link: recoveryLink) { userID in
                    self.recoveryLink = nil
                    if let userID { store.passwordWasReset(for: userID) }
                }
            } else if store.needsAccountRestore {
                VStack(spacing: 18) {
                    BrandMark(size: 34).accessibilityHidden(true)
                    if let error = store.accountRestoreError {
                        Text("Couldn’t restore your sign-in").font(.headline)
                        Text(error).foregroundStyle(Color.muted)
                        PrimaryButton(title: "Try again") { Task { await store.restoreAccount() } }
                        Button("Forget saved sign-in") { store.forgetSavedLogin() }
                    } else {
                        ProgressView("Restoring your sign-in…")
                    }
                }
                .multilineTextAlignment(.center)
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.isStaffOnlySession {
                NavigationStack { SafetyReviewView(showsSignOut: true) }
            } else if store.hasCompletedOnboarding { MainTabs() }
            else if store.isOnboarding { OnboardingView() }
            else { WelcomeView() }
        }
        .foregroundStyle(Color.ink).background(Color.paper)
        .onOpenURL { url in
            guard recoveryLink == nil, BackendAccount.isPasswordResetURL(url) else { return }
            recoveryLink = url
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await store.maintainAccountSession() }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: store.hasCompletedOnboarding)
        .sensoryFeedback(.success, trigger: store.feedbackCount)
        .overlay(alignment: .top) {
            if let feedback = store.feedback {
                Text(feedback).font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
                    .padding(.horizontal, 20).padding(.vertical, 14)
                    .foregroundStyle(Color.onPlum).background(Color.plum, in: Capsule()).padding(.horizontal, 24).padding(.top, 5)
                    .accessibilityIdentifier("feedbackBanner").allowsHitTesting(false)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    .task(id: store.feedbackCount) {
                        UIAccessibility.post(notification: .announcement, argument: feedback)
                        try? await Task.sleep(for: .seconds(3))
                        if !Task.isCancelled { store.feedback = nil }
                    }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: store.feedback)
        .alert("Let's check that", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK", role: .cancel) { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
    }
}
struct MainTabs: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private enum Destination: Hashable { case discover, likes, chats, you }
    @State private var selectedTab = Destination.discover
    @State private var isDuo = false
    @State private var chatPath: [String] = []
    @State private var pendingConversation: String?
    var body: some View {
        if #available(iOS 27.1, *) {
            tabs.onHingeChange { _, context in
                isDuo = context.hinge != nil
            }
        } else {
            tabs
        }
    }

    private var tabs: some View {
        @Bindable var store = store
        let backgroundVisibility: Visibility = isDuo && !reduceTransparency ? .hidden : .automatic
        return TabView(selection: $selectedTab) {
            Tab("Discover", systemImage: "sparkles", value: Destination.discover) {
                NavigationStack { DiscoverView(isActive: selectedTab == .discover) }
                    .toolbarBackgroundVisibility(backgroundVisibility, for: .tabBar)
            }
            Tab("Likes", systemImage: "heart", value: Destination.likes) {
                NavigationStack { LikesView(isActive: selectedTab == .likes) }
                    .toolbarBackgroundVisibility(backgroundVisibility, for: .tabBar)
            }.badge(store.unseenLikesCount)
            Tab("Chats", systemImage: "bubble.left.and.bubble.right", value: Destination.chats) {
                NavigationStack(path: $chatPath) {
                    ChatsView().navigationDestination(for: String.self) { ConversationView(conversationID: $0) }
                }
                .toolbarBackgroundVisibility(backgroundVisibility, for: .tabBar)
            }.badge(store.conversations.reduce(0) { $0 + $1.unreadCount })
            Tab("You", systemImage: "person.crop.circle", value: Destination.you) {
                NavigationStack { YouView() }
                    .toolbarBackgroundVisibility(backgroundVisibility, for: .tabBar)
            }
        }.tint(Color.plum)
            .task(id: scenePhase) {
                guard !store.isDemoSession, scenePhase == .active else { return }
                while !Task.isCancelled {
                    await store.refreshActivity()
                    do { try await Task.sleep(for: .seconds(12)) }
                    catch { return }
                }
            }
            .task(id: store.scheduledFreeLikeReset) {
                guard let reset = store.scheduledFreeLikeReset else { return }
                do { try await Task.sleep(for: .seconds(max(0, reset.timeIntervalSinceNow))) }
                catch { return }
                await store.refreshFreeLikeAllowance(at: reset)
            }
            .sheet(isPresented: $store.isShowingPlus) { PaywallView() }
            .onChange(of: selectedTab) { _, tab in
                if !store.isDemoSession && (tab == .likes || tab == .chats) {
                    Task { await store.refreshActivity() }
                }
            }
            .fullScreenCover(item: $store.presentedMatch, onDismiss: {
                if let id = pendingConversation {
                    pendingConversation = nil
                    guard store.conversations.contains(where: { $0.id == id }) else { return }
                    chatPath = [id]; selectedTab = .chats
                }
            }) { match in
                MatchCelebrationView(match: match, sayHello: {
                    pendingConversation = store.conversations.first { $0.memberID == match.memberID }?.id
                    store.presentedMatch = nil
                }, keepDiscovering: {
                    selectedTab = .discover
                    store.presentedMatch = nil
                })
            }
    }
}

/// Debug-only launch controls exercise the same environment branches as system settings.
private struct PrototypeAccessibilityChecks: ViewModifier {
    func body(content: Content) -> some View {
        #if DEBUG
        content
            .transformEnvironment(\.dynamicTypeSize) { value in
                if ProcessInfo.processInfo.arguments.contains("--largest-text") { value = .accessibility5 }
                else if ProcessInfo.processInfo.arguments.contains("--large-text") { value = .accessibility3 }
            }
            .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("--dark") ? .dark : nil)
        #else
        content
        #endif
    }
}
