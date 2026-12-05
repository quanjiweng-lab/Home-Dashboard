import SwiftUI

extension View {
    func announcementPreparationOverlay(isPresented: Bool) -> some View {
        accessibilityHidden(isPresented)
            .overlay {
                if isPresented {
                    ZStack {
                        Color.black.opacity(0.35)
                            .ignoresSafeArea()
                            .accessibilityHidden(true)
                        VStack(spacing: 16) {
                            Text("Preparing Announcement…")
                                .font(.headline)
                                .multilineTextAlignment(.center)
                            AnnouncementPreparationBar()
                        }
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                        .padding(.horizontal, 24)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
    }
}

private struct AnnouncementPreparationBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var atEnd = false

    var body: some View {
        GeometryReader { geometry in
            let segmentWidth = geometry.size.width * 0.3
            let travel = geometry.size.width - segmentWidth
            let offset = reduceMotion ? travel / 2 : (atEnd ? travel : 0)
            Capsule()
                .fill(.secondary.opacity(0.2))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: segmentWidth)
                        .offset(x: layoutDirection == .leftToRight ? offset : -offset)
                }
        }
        .frame(width: 200, height: 5)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                atEnd = true
            }
        }
    }
}
