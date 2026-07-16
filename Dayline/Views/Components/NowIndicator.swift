import SwiftUI

struct NowIndicator: View {
    let minuteOfDay: CGFloat
    let hourHeight: CGFloat

    private let dotSize: CGFloat = 8

    var body: some View {
        ZStack(alignment: .leading) {
            // Full width of the events column (including the leading hour-line extension).
            Rectangle()
                .fill(Color.red)
                .frame(height: 1.5)
                .frame(maxWidth: .infinity)

            // Left edge flush with the hour lines / column edge.
            Circle()
                .fill(Color.red)
                .frame(width: dotSize, height: dotSize)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .offset(y: (minuteOfDay / 60.0) * hourHeight - dotSize / 2)
        .allowsHitTesting(false)
    }
}
