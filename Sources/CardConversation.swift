import SwiftUI

extension Activity {
    var isAgentReply: Bool { [CardChatRoute.chatGPT.title, CardChatRoute.claudeWeb.title].contains(label) || Engine(rawValue:label) != nil || (label == "OpenCode" && ubuntuReceipt != nil) }

    var isConversationEntry: Bool {
        label == "Поручение" || isAgentReply
            || ["Ошибка запуска","Ошибка проверок","Проверки заблокированы","Ошибка передачи","Остановлено","Прервано","Передано агенту","Получено от агента"].contains(label)
    }

    func markdownSection(area: Area?,profile: UserProfile,projectFolder: String? = nil) -> MarkdownSection {
        let timestamp = date.formatted(date:.abbreviated,time:.shortened)
        let displayed = ubuntuReceipt?.chatText(text) ?? text
        if label == "Поручение" {
            return MarkdownSection(title:L("Ты"),details:timestamp,body:text,files:attachedFiles ?? [],
                                   bubble:TranscriptBubble(speaker:.user,image:profile.photo,initials:L("Я")))
        }
        if isAgentReply {
            let person = authorName ?? area?.agent
            let title = [person,label].compactMap { $0 }.joined(separator:" · ")
            let details = [role.map(L),reportedModel ?? requestedModel,requestedEffort?.title,requestedSpeed?.title,
                           speedApplied == false ? L("Скорость не включена") : nil,
                           timestamp].compactMap { $0 }.joined(separator:" · ")
            let portrait = (authorPortrait ?? area?.photo).flatMap { Portrait.image(for:$0) }
            return MarkdownSection(title:title,details:details,body:displayed,color:Color.agentName,
                                   bubble:TranscriptBubble(speaker:.agent,image:portrait,initials:String((person ?? label).prefix(1)).uppercased()),
                                   question:role == "Вопрос",projectFolder:projectFolder)
        }
        return MarkdownSection(title:L(label),details:timestamp,body:displayed,color:label.hasPrefix("Ошибка ") ? .orange : .muted,
                               bubble:TranscriptBubble(speaker:.wms,initials:"·"))
    }
}

struct CardConversation: View {
    private struct ScrollMetrics: Equatable {
        let height: CGFloat
        let nearBottom: Bool
    }
    let card: Card
    let area: Area?
    let projectFolder: String
    @ObservedObject var profile: UserProfile
    var emptyMessage: String? = nil
    var runActivity: RunActivityView? = nil
    @ViewState private var nearBottom = true
    @ViewState private var initialScrollPending = true
    private var messages: [Activity] { card.visibleActivity.filter(\.isConversationEntry) }

    var body: some View {
        let messages = messages
        let ticket = card.isSupportTicket ? TicketContent(card) : nil
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment:.leading,spacing:15) {
                    if let ticket { TicketSummary(card:card,content:ticket) }
                    if ticket != nil || !card.detail.isEmpty || !messages.isEmpty {
                        ReadableMarkdown(sections:conversation(ticket:ticket,messages:messages))
                            .frame(maxWidth:.infinity,alignment:.leading)
                    } else if card.ubuntuJob == nil {
                        Text(emptyMessage ?? L("Напиши первое поручение для этой задачи.")).foregroundStyle(Color.muted)
                    }
                    if let job = card.ubuntuJob {
                        if let prompt = job.originalMessage { Text(verbatim:prompt).textSelection(.enabled) }
                        Text("OpenCode · " + job.title).font(.headline).foregroundStyle(Color.pine)
                        let steps = job.chatSteps
                        Text(verbatim:steps.isEmpty ? "Ждём сведения от исполнителей." : steps.joined(separator:"\n\n"))
                            .textSelection(.enabled)
                    }
                    if let runActivity { runActivity }
                    Color.clear.frame(height:1).id("conversation-bottom").accessibilityHidden(true)
                }.padding(14).frame(maxWidth:.infinity,alignment:.leading)
            }
            .accessibilityIdentifier("card-conversation")
            .defaultScrollAnchor(.bottom,for:.initialOffset)
            .defaultScrollAnchor(.top,for:.alignment)
            .onScrollGeometryChange(for:ScrollMetrics.self) { geometry in
                ScrollMetrics(height:geometry.contentSize.height,nearBottom:geometry.visibleRect.maxY >= geometry.contentSize.height - 75)
            } action: { previous,current in
                nearBottom = current.nearBottom
                if current.height > 0 && (initialScrollPending || (current.height > previous.height + 1 && previous.nearBottom)) {
                    initialScrollPending = false
                    DispatchQueue.main.async { reader.scrollTo("conversation-bottom",anchor:.bottom) }
                }
            }
            .onChange(of:messages.last?.id) { _,id in
                if id != nil, nearBottom || messages.last?.label == "Поручение" {
                    DispatchQueue.main.async { reader.scrollTo("conversation-bottom",anchor:.bottom) }
                }
            }
            .overlay(alignment:.bottomTrailing) {
                if !nearBottom {
                    Button { reader.scrollTo("conversation-bottom",anchor:.bottom) } label:{
                        Image(systemName:"arrow.down").font(.system(size:13,weight:.semibold))
                    }.buttonStyle(SoftButton()).help(L("К последним сообщениям"))
                        .accessibilityLabel(L("К последним сообщениям")).padding(12)
                }
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }

    private func conversation(ticket: TicketContent?,messages: [Activity]) -> [MarkdownSection] {
        var sections: [MarkdownSection] = []
        if let ticket { sections = ticket.markdownSections }
        else if !card.detail.isEmpty {
            sections.append(MarkdownSection(title:L("Постановка"),body:card.detail,role:.heading,color:.ink))
        }
        if !messages.isEmpty {
            sections.append(MarkdownSection(title:L("Работа с агентом"),role:.heading,color:.ink))
            sections.append(contentsOf:messages.map { $0.markdownSection(area:area,profile:profile,projectFolder:projectFolder) })
        }
        return sections
    }
}
