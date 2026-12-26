import SwiftUI

struct WatchRemoteView: View {
    @EnvironmentObject private var session: WatchSessionController

    private let watchAccent = Color(red: 0.79, green: 0.81, blue: 1)

    private var controlsEnabled: Bool {
        session.isReachable && session.snapshot.isPromptActive
    }

    private var paceLabel: String {
        // The phone sends the original compact label regardless of the watch language.
        let label = session.snapshot.paceLabel
        guard label.hasSuffix("w"), let words = Int(label.dropLast()) else { return label }
        return kyuvaText("%dw", words)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                VStack(spacing: 2) {
                    Text(session.snapshot.scriptTitle)
                        .font(.headline)
                        .lineLimit(1)
                    Text(session.statusText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                ProgressView(value: session.snapshot.progress)
                    .tint(watchAccent)
                    .accessibilityLabel(kyuvaText("Prompt progress"))
                    .accessibilityValue(kyuvaText("%d percent", Int(session.snapshot.progress * 100)))

                Button {
                    session.send(.togglePlayback)
                } label: {
                    Image(systemName: session.snapshot.isPaused ? "play.fill" : "pause.fill")
                        .font(.title)
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .tint(watchAccent)
                .disabled(!controlsEnabled)
                .accessibilityLabel(session.snapshot.isPaused ? kyuvaText("Play") : kyuvaText("Pause"))

                HStack(spacing: 8) {
                    Button {
                        session.send(.slower)
                    } label: {
                        Image(systemName: "minus")
                    }
                    .accessibilityLabel(kyuvaText("Slower"))

                    Text(paceLabel)
                        .font(.caption.monospacedDigit().bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .frame(minWidth: 36)
                        .accessibilityLabel(kyuvaText("Current pace"))
                        .accessibilityValue(paceLabel)

                    Button {
                        session.send(.faster)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(kyuvaText("Faster"))
                }
                .disabled(!controlsEnabled)

                Button {
                    session.send(.reset)
                } label: {
                    Label(kyuvaText("Start over"), systemImage: "backward.end.fill")
                }
                .buttonStyle(.bordered)
                .disabled(!controlsEnabled)
            }
            .padding(.horizontal, 4)
        }
    }
}
