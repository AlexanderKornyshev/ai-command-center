import SwiftUI
import AppKit

struct TaskSplit<BoardView:View, TaskView:View>: View {
    @AppStorage("desk.split.fraction") private var fraction = 0.5
    @ViewState private var dragX: CGFloat?
    @ViewBuilder let board: (CGFloat) -> BoardView
    @ViewBuilder let detail: () -> TaskView

    var body: some View {
        GeometryReader { geometry in
            let available = max(1,geometry.size.width - 8)
            let left = min(max(470,dragX ?? available * fraction), available - 450)
            HStack(spacing:0) {
                board(left).frame(width:left).clipped()
                Rectangle().fill(Color.sidebar).frame(width:8)
                    .overlay { Rectangle().fill(Color.hairline).frame(width:1) }
                    .overlay { Capsule().fill(Color.muted).frame(width:3,height:34) }
                    .contentShape(Rectangle())
                    .onHover { entered in if entered { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
                    .gesture(DragGesture(minimumDistance:1,coordinateSpace:.named("task-desk"))
                        .onChanged { dragX = $0.location.x - 4 }
                        .onEnded { value in
                            fraction = min(max(470,value.location.x-4),available-450)/available
                            dragX = nil
                        })
                    .onTapGesture(count:2) { fraction = 0.5 }
                    .accessibilityLabel(L("Ширина доски")).accessibilityValue(L("%d процентов",Int(100*left/available)))
                    .accessibilityAdjustableAction { direction in
                        fraction = min(max(470,left + (direction == .increment ? 30 : -30)),available-450)/available
                    }
                detail().frame(width:available-left).frame(maxHeight:.infinity).background(Color.paper).clipped()
            }.coordinateSpace(name:"task-desk")
        }
    }
}
