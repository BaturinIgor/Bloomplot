import SwiftUI
import BloomCore

struct WinOverlay: View {
    @ObservedObject var model: GameModel
    let onNext: () -> Void
    let onHome: () -> Void
    @State private var shown = 0
    @State private var petals = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 14) {
                OutlinedText(text: "Garden in bloom!", size: 34, color: Color(red: 1, green: 0.93, blue: 0.6))
                HStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { i in
                        Art.image("cur_star").resizable().scaledToFit()
                            .frame(width: i == 1 ? 74 : 60, height: i == 1 ? 74 : 60)
                            .opacity(i < model.stars ? 1 : 0.25)
                            .saturation(i < model.stars ? 1 : 0)
                            .scaleEffect(shown > i ? 1 : 0.2)
                            .offset(y: i == 1 ? -8 : 0)
                    }
                }
                HStack(spacing: 6) {
                    Art.image("cur_coin").resizable().scaledToFit().frame(width: 30, height: 30)
                    OutlinedText(text: "+\(Scoring.coins(kind: model.kind, stars: model.stars))", size: 24)
                }
                Art.image("gardener_cheer").resizable().scaledToFit().frame(height: 150)
                    .offset(y: petals ? -6 : 6)
                Button(action: onNext) {
                    OutlinedText(text: "Next garden", size: 24)
                        .padding(.horizontal, 36).padding(.vertical, 14)
                        .background(Capsule().fill(Color(red: 0.42, green: 0.72, blue: 0.3)))
                        .overlay(Capsule().stroke(Color(red: 0.25, green: 0.45, blue: 0.15), lineWidth: 3))
                }
                .buttonStyle(Squish())
                Button(action: onHome) { OutlinedText(text: "Home", size: 18) }.buttonStyle(Squish())
            }
            .padding(24)
        }
        .onAppear {
            for i in 0..<3 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25 + Double(i) * 0.22) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.45)) { shown = i + 1 }
                    if i < model.stars { Haptics.soft() }
                }
            }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { petals = true }
        }
    }
}

struct HomeScreen: View {
    @EnvironmentObject var progress: Progress
    let onPlay: () -> Void
    @State private var bob = false

    var body: some View {
        ZStack {
            GardenBackground(zone: .cottage, puzzle: false)
            VStack(spacing: 18) {
                Spacer()
                OutlinedText(text: "Bloomplot", size: 52, color: Color(red: 1, green: 0.95, blue: 0.75))
                OutlinedText(text: "Garden Logic Puzzle", size: 18)
                Art.image("gardener_wave").resizable().scaledToFit().frame(maxHeight: 280)
                    .offset(y: bob ? -5 : 5)
                HStack(spacing: 6) {
                    Art.image("cur_star").resizable().scaledToFit().frame(width: 28, height: 28)
                    OutlinedText(text: "\(progress.totalStars)", size: 20)
                }
                Button(action: onPlay) {
                    OutlinedText(text: "Play  ·  Level \(progress.level)", size: 26)
                        .padding(.horizontal, 36).padding(.vertical, 16)
                        .background(Capsule().fill(Color(red: 0.42, green: 0.72, blue: 0.3)))
                        .overlay(Capsule().stroke(Color(red: 0.25, green: 0.45, blue: 0.15), lineWidth: 3))
                }
                .buttonStyle(Squish())
                Spacer()
            }
            .padding(16)
        }
        .onAppear { withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { bob = true } }
    }
}
