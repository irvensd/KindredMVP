import SwiftUI

struct ChatsView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppStore.self) private var store
    @State private var search = ""
    @State private var unreadOnly = false
    @FocusState private var searching: Bool
    private var visibleConversations: [Conversation] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.conversations.filter { conversation in
            (!unreadOnly || conversation.unreadCount > 0) &&
            (query.isEmpty || store.member(conversation.memberID)?.name.localizedStandardContains(query) == true)
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Chats")
                        .font(.largeTitle.weight(.semibold))
                        .tracking(-1)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("chatsTitle")
                    if store.isDemoSession {
                        Text("Demo messages stay on this device.")
                            .font(.footnote).foregroundStyle(Color.muted)
                    }
                }
                if let error = store.activityLoadError {
                    NoteCard(symbol: "wifi.exclamationmark", text: error)
                    Button("Refresh chats") { Task { await store.refreshActivity() } }
                }
                if !store.conversations.isEmpty {
                    VStack(spacing: 14) {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass").foregroundStyle(Color.muted).accessibilityHidden(true)
                            TextField("Search by name", text: $search)
                                .focused($searching).submitLabel(.search)
                                .autocorrectionDisabled().textInputAutocapitalization(.never)
                                .accessibilityIdentifier("conversationSearch")
                                .onSubmit { searching = false }
                            if !search.isEmpty {
                                Button { search = "" } label: {
                                    Image(systemName: "xmark.circle.fill").frame(minWidth: 44, minHeight: 44)
                                }.foregroundStyle(Color.muted).accessibilityLabel("Clear name search")
                            }
                        }.padding(.horizontal, 14).frame(minHeight: 52)
                            .background(Color.surface, in: RoundedRectangle(cornerRadius: 18))
                        Picker("Conversations", selection: $unreadOnly) {
                            Text("All").tag(false)
                            Text("Unread").tag(true)
                        }.pickerStyle(.segmented).accessibilityIdentifier("conversationFilter")
                    }
                }
                if store.conversations.isEmpty {
                    EmptyState(symbol: "bubble.left", title: "Your next hello is waiting", message: store.isDemoSession ? "Like back from Likes to start a local chat." : "You don’t have any conversations yet.")
                } else if visibleConversations.isEmpty {
                    EmptyState(
                        symbol: unreadOnly ? "envelope.open" : "magnifyingglass",
                        title: search.trimmed.isEmpty ? "You're all caught up" : "No conversations found",
                        message: search.trimmed.isEmpty ? "Your conversations will appear here when there are unread messages." : "Try another name or view all conversations."
                    )
                    Button("Show all conversations") { search = ""; unreadOnly = false; searching = false }
                        .frame(minHeight: 44)
                } else {
                    VStack(spacing: 0) {
                        ForEach(visibleConversations) { conversation in
                            if let profile = store.member(conversation.memberID) {
                                NavigationLink(value: conversation.id) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack(alignment: .top, spacing: 16) {
                                            Avatar(profile: profile, size: 70)
                                            VStack(alignment: .leading, spacing: 8) {
                                                if typeSize.isAccessibilitySize {
                                                    Text(profile.name).font(.headline).foregroundStyle(Color.ink)
                                                    if let date = conversation.messages.last?.createdAt {
                                                        Text(previewDate(date)).font(.caption).foregroundStyle(Color.muted)
                                                    }
                                                } else {
                                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                                        Text(profile.name).font(.headline).foregroundStyle(Color.ink)
                                                        Spacer()
                                                        if let date = conversation.messages.last?.createdAt {
                                                            Text(previewDate(date)).font(.caption).foregroundStyle(Color.muted).fixedSize()
                                                        }
                                                    }
                                                    messagePreview(conversation)
                                                }
                                            }
                                            if typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                                            if conversation.unreadCount > 0 {
                                                Text("\(conversation.unreadCount)").font(.caption2.bold()).foregroundStyle(Color.onPlum).padding(7).background(Color.plum, in: Circle()).accessibilityLabel("\(conversation.unreadCount) unread messages")
                                            }
                                        }
                                        if typeSize.isAccessibilitySize { messagePreview(conversation) }
                                    }.padding(.vertical, 18)
                                }.buttonStyle(KindredPressStyle()).accessibilityIdentifier("conversation-\(conversation.memberID)")
                                if conversation.id != visibleConversations.last?.id {
                                    Divider().padding(.leading, typeSize.isAccessibilitySize ? 0 : 86)
                                }
                            }
                        }
                }
                }
                VStack(spacing: 10) {
                    Image(systemName: "leaf").font(.title2).foregroundStyle(Color.plum)
                    Text("Be curious. Be kind. Be yourself.").font(.subheadline).foregroundStyle(Color.muted)
                }.frame(maxWidth: .infinity).padding(.top, 30)
            }.padding(24)
        }.scrollDismissesKeyboard(.interactively)
            .onDisappear { searching = false }
            .refreshable { await store.refreshActivity() }
            .background(Color.paper).scrollEdgeEffectStyle(.hard, for: .bottom).modifier(StatusAreaProtection()).toolbar(.hidden, for: .navigationBar)
    }
    private func messagePreview(_ conversation: Conversation) -> some View {
        let draft = store.draft(for: conversation.id).trimmed
        return Group {
            if draft.isEmpty {
                Text(conversation.preview)
            } else {
                let excerpt = draft.split(whereSeparator: \.isNewline).joined(separator: " ")
                Text("\(Text("Draft").fontWeight(.semibold).foregroundStyle(Color.plum)) · \(excerpt)")
            }
        }
        .font(.subheadline).foregroundStyle(Color.muted)
        .lineLimit(2).multilineTextAlignment(.leading)
    }
    private func previewDate(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? date.formatted(date: .omitted, time: .shortened) : date.formatted(date: .abbreviated, time: .omitted)
    }
}
struct ConversationView: View {
    @Environment(AppStore.self) private var store
    let conversationID: String
    private var draft: String {
        get { store.draft(for: conversationID) }
        nonmutating set { store.updateDraft(newValue, conversationID: conversationID) }
    }
    @FocusState private var composing: Bool
    @State private var pendingStarter: String?
    @State private var historyAnchor: String?
    @State private var nearLatestMessage = true
    @Environment(\.kindredReduceMotion) private var reduceMotion
    private var conversation: Conversation? { store.conversations.first { $0.id == conversationID } }
    var body: some View {
        Group {
            if let conversation, let profile = store.member(conversation.memberID) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 20) {
                            if conversation.messages.isEmpty {
                                if let starter = profile.conversationStarters.first {
                                    VStack(alignment: .leading, spacing: 12) {
                                        Text(starter.question).font(.caption.weight(.semibold)).foregroundStyle(Color.plum)
                                        Text("“\(starter.answer)”").font(.body)
                                        Divider()
                                        Text(starter.draft).font(.headline)
                                        Button("Use this question") { chooseStarter(starter) }
                                            .frame(minHeight: 44)
                                            .accessibilityHint("Fills the message field for you to edit.")
                                            .accessibilityIdentifier("starter-\(starter.id)")
                                    }
                                    .padding(20).frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.sand, in: RoundedRectangle(cornerRadius: 24))
                                } else {
                                    Text("Say hello to \(profile.name)").font(.headline)
                                }
                            }
                            if conversation.hasOlderMessages == true {
                                VStack(spacing: 8) {
                                    if let error = store.historyErrors[conversationID] {
                                        Text(error).font(.footnote).foregroundStyle(Color.muted)
                                    }
                                    Button {
                                        historyAnchor = conversation.messages.first?.id
                                        Task { await store.loadOlderMessages(conversationID) }
                                    } label: {
                                        Group {
                                            if store.loadingHistory.contains(conversationID) {
                                                ProgressView("Loading older messages…")
                                            } else {
                                                Text("Load older messages")
                                            }
                                        }
                                        .padding(.horizontal, 16)
                                        .frame(minHeight: 44)
                                        .background(Color.surface, in: Capsule())
                                        .contentShape(Capsule())
                                    }
                                    .buttonStyle(KindredPressStyle())
                                    .foregroundStyle(Color.plum)
                                    .font(.subheadline.weight(.medium))
                                    .disabled(store.loadingHistory.contains(conversationID))
                                    .accessibilityIdentifier("loadOlderMessages")
                                }.frame(maxWidth: .infinity)
                            }
                            ForEach(conversation.days()) { day in
                                Text(day.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().year()))
                                    .font(.caption.weight(.medium)).foregroundStyle(Color.muted)
                                    .frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
                                    .accessibilityIdentifier("messageDay")
                                ForEach(day.messages) { message in
                                    MessageBubble(message: message, memberName: profile.name).id(message.id)
                                }
                            }
                            Color.clear.frame(height: 1).id("bottom")
                        }.padding(20)
                    }
                        .contentShape(Rectangle())
                        .onTapGesture { composing = false }
                        .accessibilityIdentifier("conversationHistory")
                        .scrollDismissesKeyboard(.interactively)
                        .defaultScrollAnchor(conversation.messages.isEmpty ? .top : .bottom, for: .initialOffset)
                        .defaultScrollAnchor(.top, for: .alignment)
                        .onScrollGeometryChange(for: Bool.self) { geometry in
                            geometry.contentSize.height - geometry.visibleRect.maxY < 100
                        } action: { _, nearLatest in
                            nearLatestMessage = nearLatest
                            if nearLatest && !store.isDemoSession { store.markRead(conversationID) }
                        }
                        .onChange(of: conversation.messages.first?.id) { _, _ in
                            guard let anchor = historyAnchor,
                                  conversation.messages.contains(where: { $0.id == anchor }) else { return }
                            historyAnchor = nil
                            proxy.scrollTo(anchor, anchor: .top)
                        }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in
                            if composing { proxy.scrollTo("bottom", anchor: .bottom) }
                        }
                        .onChange(of: conversation.messages.last?.id) { _, _ in
                            guard store.isDemoSession || nearLatestMessage || composing else { return }
                            if !store.isDemoSession { store.markRead(conversationID) }
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
                        }
                        .onChange(of: composing) { _, focused in
                            if focused { proxy.scrollTo("bottom", anchor: .bottom) }
                        }
                        .onAppear { store.markRead(conversationID) }
                        .onDisappear { composing = false }
                    .safeAreaInset(edge: .bottom) {
                        VStack(spacing: 8) {
                            HStack(alignment: .bottom, spacing: 10) {
                                if !conversation.messages.isEmpty && !composing && !profile.conversationStarters.isEmpty {
                                    Menu {
                                        ForEach(profile.conversationStarters) { starter in
                                            Button(starter.draft) { chooseStarter(starter) }
                                                .accessibilityIdentifier("starter-\(starter.id)")
                                        }
                                    } label: {
                                        Text("Ideas").font(.footnote.weight(.semibold))
                                            .frame(minWidth: 44, minHeight: 44)
                                    }
                                    .accessibilityLabel("Conversation ideas")
                                    .accessibilityIdentifier("conversationIdeas")
                                }
                                TextField("Write a message…", text: Binding(get: { draft }, set: { draft = $0 }), axis: .vertical).lineLimit(1...5).focused($composing)
                                    .padding(.horizontal, 16).padding(.vertical, 13).background(Color.surface, in: RoundedRectangle(cornerRadius: 24)).accessibilityIdentifier("messageComposer")
                                    .accessibilityAction(named: "Dismiss keyboard") { composing = false }
                                Button {
                                    if store.isDemoSession {
                                        if store.send(draft, conversationID: conversationID) { draft = "" }
                                    } else {
                                        let text = draft
                                        Task {
                                            if await store.sendLive(text, conversationID: conversationID) {
                                                proxy.scrollTo("bottom", anchor: .bottom)
                                            }
                                        }
                                    }
                                } label: { Image(systemName: "arrow.up").font(.headline).frame(width: 48, height: 48).foregroundStyle(Color.onPlum).background(Color.plum, in: Circle()) }
                                    .buttonStyle(KindredPressStyle())
                                    .disabled(draft.trimmed.isEmpty || draft.trimmed.count > 2000 || store.isSending.contains(conversationID))
                                    .accessibilityLabel(store.isDemoSession ? "Save demo message" : "Send message").accessibilityIdentifier("sendMessage")
                            }
                            if draft.trimmed.count > 2000 {
                                Text("Keep your message to 2,000 characters.").font(.caption2).foregroundStyle(Color.muted)
                            } else if store.isDemoSession {
                                Text("Demo chat · Nothing is sent; replies are not generated.").font(.caption2).foregroundStyle(Color.muted)
                            } else if store.isSending.contains(conversationID) {
                                Text("Sending…").font(.caption2).foregroundStyle(Color.muted)
                            }
                        }.padding(.horizontal, 16).padding(.vertical, 10).background(Color.paper)
                    }
                }
            } else {
                EmptyState(symbol: "hand.raised", title: "Conversation unavailable", message: "This connection has ended or the profile was blocked. The chat is no longer available.")
            }
        }.background(Color.paper).navigationTitle(conversation.flatMap { store.member($0.memberID)?.name } ?? "Conversation").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let conversation, let profile = store.member(conversation.memberID) {
                    ToolbarItem(placement: .principal) {
                        NavigationLink { ProfileDetailView(memberID: profile.id) } label: {
                            HStack(spacing: 8) {
                                Avatar(profile: profile, size: 30).accessibilityHidden(true)
                                Text(profile.name).font(.headline).lineLimit(1)
                            }
                            .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel("View \(profile.name)’s profile")
                        .accessibilityIdentifier("chatMemberProfile")
                    }
                    ToolbarItem(placement: .topBarTrailing) { SafetyMenu(memberID: conversation.memberID) }
                }
            }
            .alert("Replace your draft?", isPresented: Binding(get: { pendingStarter != nil }, set: { if !$0 { pendingStarter = nil } })) {
                Button("Use suggestion") { if let text = pendingStarter { useStarter(text) }; pendingStarter = nil }
                Button("Keep my draft", role: .cancel) { pendingStarter = nil }
            } message: { Text("The suggestion only fills the composer. Nothing is sent until you tap the send button.") }
    }
    private func useStarter(_ text: String) {
        draft = text
        composing = true
    }
    private func chooseStarter(_ starter: ConversationStarter) {
        if draft.trimmed.isEmpty { useStarter(starter.draft) }
        else { pendingStarter = starter.draft }
    }
}
struct MessageBubble: View {
    @Environment(AppStore.self) private var store
    let message: Message
    let memberName: String
    private var outgoing: Bool { message.senderID == "me" }
    var body: some View {
        HStack {
            if outgoing { Spacer(minLength: 35) }
            VStack(alignment: outgoing ? .trailing : .leading, spacing: 6) {
                Text(message.text).font(.body).padding(16).foregroundStyle(outgoing ? Color.onPlum : Color.ink)
                    .background(outgoing ? Color.plum : Color.surface, in: RoundedRectangle(cornerRadius: 22))
                HStack(spacing: 5) {
                    Text(message.createdAt, style: .time)
                    if outgoing && store.isDemoSession { Text("· saved locally") }
                }.font(.caption2).foregroundStyle(Color.muted)
            }
            if !outgoing { Spacer(minLength: 35) }
        }.accessibilityElement(children: .combine).accessibilityLabel("\(outgoing ? "You" : memberName): \(message.text). \(message.createdAt.formatted(date: .abbreviated, time: .shortened)). \(store.isDemoSession ? (outgoing ? "Saved locally" : "Sample message") : "")")
    }
}
