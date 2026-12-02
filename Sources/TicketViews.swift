import SwiftUI

struct TicketFacts: View {
    let card: Card
    let content: TicketContent
    let compact: Bool
    private func field(_ label: String,_ value: String,_ symbol: String) -> some View {
        VStack(alignment:.leading,spacing:3) {
            Label(label,systemImage:symbol).font(.system(size:compact ? 11 : 13,weight:.medium)).foregroundStyle(Color.muted)
            Text(verbatim:value).font(.system(size:compact ? 13 : 16,weight:.medium))
                .fixedSize(horizontal:false,vertical:true)
        }.frame(maxWidth:.infinity,alignment:.leading).accessibilityElement(children:.combine)
    }
    var body: some View {
        LazyVGrid(columns:[GridItem(.adaptive(minimum:compact ? 115 : 155),spacing:12,alignment:.topLeading)],alignment:.leading,spacing:compact ? 9 : 13) {
            field(L("Группа"),card.feedGroup ?? L("Без группы"),"person.3")
            field(L("Ответственный"),content.info.assignee ?? L("Не назначен"),"person")
            field(L("Создан"),TicketInfo.dateText(content.info.created) ?? L("Нет данных"),"calendar")
            field(L("Сообщений"),content.countKnown ? String(content.posts.count) : L("Нет данных"),"text.bubble")
            if !compact {
                field(L("Статус"),content.info.displayedStatus,"circle.dotted")
                if let requester = content.info.requester { field(L("Автор"),requester,"person.crop.circle") }
            }
        }
    }
}

struct TicketSummary: View {
    let card: Card
    let content: TicketContent

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Label(L("Сведения о тикете"),systemImage:"ticket").font(.system(size:20,weight:.semibold))
                Spacer()
            }
            TicketFacts(card:card,content:content,compact:false)
        }.padding(16).background(Color.panel,in:RoundedRectangle(cornerRadius:12))
            .textSelection(.enabled)
    }
}

extension TicketContent {
    var markdownSections: [MarkdownSection] {
        let heading = MarkdownSection(title:L("Переписка в WMS"),body:posts.isEmpty ? L("В тикете пока нет сообщений.") : "",role:.heading,color:.ink)
        return [heading] + posts.map { post in
            let note = post.visibility == "internal" ? L("Внутренняя заметка") : nil
            let details = [note,TicketInfo.dateText(post.date)].compactMap { $0 }.joined(separator:" · ")
            let initials = post.byline.split(whereSeparator:\.isWhitespace).prefix(2).compactMap(\.first)
            return MarkdownSection(title:post.byline,details:details,body:post.body,files:post.files,color:note == nil ? .muted : .orange,
                                   bubble:TranscriptBubble(speaker:.wms,initials:String(initials).uppercased()))
        }
    }
}
