import SwiftUI

struct AgentApprovalPanel: View {
    let request: AgentApproval
    let count: Int
    let activePolicy: AgentApprovalPolicy?
    let nextPolicy: AgentApprovalPolicy?
    let respond: (Bool) -> Void

    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Label(L("Требуется подтверждение"),systemImage:"hand.raised.fill")
                    .fontWeight(.semibold).foregroundStyle(Color.orange)
                Spacer()
                if count > 1 { Text(L("Запросов: %d",count)).foregroundStyle(Color.muted) }
            }
            Text(request.engine.rawValue + " · " + request.title).fontWeight(.medium)
            if let activePolicy {
                Text(L("Режим текущего запуска — «%@».",activePolicy.title))
                    .foregroundStyle(Color.muted)
                if let nextPolicy, nextPolicy != activePolicy {
                    Text(L("Режим «%@» вступит в силу при следующем запуске. Остановка вернёт поручение в черновик.",nextPolicy.title))
                        .foregroundStyle(Color.muted)
                        .fixedSize(horizontal:false,vertical:true)
                }
            }
            if let reason = request.reason, !reason.isEmpty {
                Text(verbatim:reason).textSelection(.enabled)
            }
            ViewThatFits(in:.vertical) {
                details.fixedSize(horizontal:false,vertical:true)
                ScrollView { details }
            }.frame(maxHeight:130)
            HStack {
                Spacer()
                Button(L("Отклонить")) { respond(false) }.buttonStyle(SoftButton())
                    .accessibilityIdentifier("decline-agent-action")
                Button(request.untilTurnEnd ? L("Разрешить до конца запуска") : L("Разрешить один раз")) { respond(true) }.buttonStyle(SolidButton())
                    .accessibilityIdentifier("allow-agent-action")
            }
        }.font(.callout).padding(11)
            .background(Color.panel,in:RoundedRectangle(cornerRadius:9))
            .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(Color.orange.opacity(0.65)))
            .accessibilityIdentifier("agent-approval-request")
    }

    private var details: some View {
        Text(verbatim:request.details)
            .font(.system(.caption,design:.monospaced)).textSelection(.enabled)
            .frame(maxWidth:.infinity,alignment:.leading).padding(7)
            .background(Color.sidebar,in:RoundedRectangle(cornerRadius:5))
    }
}
