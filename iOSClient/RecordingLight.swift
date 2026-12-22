import SwiftUI

/// Over the picture while this window records the stream (#284, docs/recording-plan.md; #303's RecordingBadge):
/// the count (3, 2, 1, large, spoken), then the light in the picture's top-leading corner, or its bottom-leading
/// one while the link's line shows across the top (the plan's "its corner by the link's line"): a red dot with
/// the movie's time and size ("0:42 · 126 MB", "· 4 min left" while space is low), "Starting…" until its first
/// picture. On screen whenever a recording runs, Full Screen included (App Review 2.5.14: a clear indication
/// while it records); never in the movie, which is the Mac's picture alone. Takes no touches.
struct RecordingLight: View {
    @ObservedObject var client: StreamClient
    var linkLineShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let r = client.recording
        switch r.phase {
        case .counting(let n):
            Text(RecordingPolicy.Copy.count(n))
                .font(.system(size: 72, weight: .semibold).monospacedDigit())
                .foregroundStyle(Palette.text)
                .contentTransition(.numericText(countsDown: true))
                .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: n)
                .frame(width: 132, height: 132)
                .picturePlate(Circle())
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
                .accessibilityLabel(RecordingPolicy.Copy.countSpoken(n))
        case .starting, .recording:
            let seconds: Double? = r.phase == .recording ? r.seconds ?? 0 : nil
            HStack(spacing: 6) {
                Circle()
                    .fill(r.phase == .recording ? Color.red : Color.red.opacity(0.45))
                    .frame(width: 10, height: 10)
                Text(RecordingPolicy.Copy.light(seconds: seconds, bytes: r.bytes, minutesLeft: r.minutesLeft))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
            }
            .padding(.leading, 10)
            .padding(.trailing, 12)
            .frame(height: 30)
            // Solid, not glass: it stays as long as the recording does, over a picture that moves.
            .lastingPlate(Capsule(style: .continuous))
            .foregroundStyle(r.minutesLeft == nil ? Palette.text : Palette.signal)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(RecordingPolicy.Copy.lightSpoken(seconds: seconds, bytes: r.bytes, minutesLeft: r.minutesLeft))
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: linkLineShown ? .bottomLeading : .topLeading)
            .allowsHitTesting(false)
        case .idle, .finishing:
            EmptyView()
        }
    }
}

/// The note after a recording, over the stream in the clipboard chip's corner (never with the chip: the chip
/// waits while it shows), and on the connect screen after a session ended while recording.
struct RecordingNoteView: View {
    let note: RecordingNote

    var body: some View {
        ChipNote(symbol: note.warning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill", warning: note.warning, text: note.text)
    }
}
