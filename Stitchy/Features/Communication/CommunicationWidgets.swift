// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Mute, camera and leave for the live call. Used in the island header and the Meeting widget.
struct MeetingButtons: View {
    var diameter: CGFloat = 22
    @Environment(MeetingControlManager.self) private var meetings
    @Environment(SystemControls.self) private var controls

    var body: some View {
        if let m = meetings.meeting {
            let muted = m.micMuted ?? controls.micMuted
            HStack(spacing: 4) {
                button(muted ? "mic.slash.fill" : "mic.fill", tint: muted ? .red : .white,
                       help: muted ? "Unmute (\(m.app))" : "Mute (\(m.app))") { meetings.toggleMute() }
                if let video = m.videoOn {
                    button(video ? "video.fill" : "video.slash.fill", tint: video ? .white : .red,
                           help: video ? "Turn camera off" : "Turn camera on") { meetings.toggleVideo() }
                }
                if m.canLeave {
                    button("phone.down.fill", tint: .white, fill: .red, help: "Leave \(m.app) call") { meetings.leave() }
                }
            }
        }
    }

    private func button(_ symbol: String, tint: Color, fill: Color? = nil, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: diameter * 0.5, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(tint)
                .frame(width: diameter, height: diameter)
                .background(Circle().fill(fill ?? .white.opacity(0.1)))
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Home widget: the call that's live now, with its controls.
struct MeetingWidget: View {
    let size: WidgetSize
    @Environment(MeetingControlManager.self) private var meetings

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("MEETING").font(DS.label).tracking(0.8).foregroundStyle(Color.tertiaryText)
            if let m = meetings.meeting {
                Text(m.app).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                MeetingButtons(diameter: size == .small ? 28 : 32)
            } else {
                Spacer(minLength: 0)
                Text("No call right now").font(DS.caption).foregroundStyle(Color.secondaryText)
                Text("Zoom, Teams, FaceTime or Google Meet").font(DS.caption).foregroundStyle(Color.tertiaryText).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Home widget: recent messages with an inline reply.
struct MessagesWidget: View {
    let size: WidgetSize
    @Environment(NotificationMirror.self) private var mirror

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("MESSAGES").font(DS.label).tracking(0.8).foregroundStyle(Color.tertiaryText)
            let items = mirror.recent.filter { $0.kind != .call }
            if let first = items.first {
                MessageRow(item: first, expanded: true)
                if size.rows > 1 {
                    ForEach(items.dropFirst().prefix(3)) { MessageRow(item: $0, expanded: false) }
                }
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
                Text("No new messages").font(DS.caption).foregroundStyle(Color.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// One message: sender, text, and a reply field (or Open, when the app has no quick reply).
struct MessageRow: View {
    let item: NotificationMirror.Incoming
    var expanded = true
    @Environment(NotificationMirror.self) private var mirror
    @State private var draft = ""
    @State private var replying = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "message.fill").font(.system(size: 10)).foregroundStyle(Color.accent)
                Text(item.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(item.app).font(DS.caption).foregroundStyle(Color.tertiaryText).lineLimit(1)
                Spacer(minLength: 4)
                status
                if item.replier != nil, !replying {
                    smallButton("arrowshape.turn.up.left.fill", help: "Reply") { replying = true }
                }
                if item.opener != nil {
                    smallButton("arrow.up.forward.app", help: item.replier == nil ? "Reply in \(item.app)" : "Open in \(item.app)") { mirror.open(item) }
                }
            }
            if let body = item.body {
                Text(body).font(.system(size: 11)).foregroundStyle(Color.secondaryText).lineLimit(expanded ? 2 : 1)
            }
            if replying || (expanded && item.replier != nil && mirror.replyStates[item.id] == nil) {
                HStack(spacing: 6) {
                    TextField("Reply…", text: $draft)
                        .textFieldStyle(.plain).font(.system(size: 12))
                        .onSubmit(send)
                    Button(action: send) {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 17)).foregroundStyle(draft.isEmpty ? Color.tertiaryText : Color.accent)
                    }
                    .buttonStyle(.plainHit).disabled(draft.isEmpty).help("Send").accessibilityLabel("Send reply")
                }
                .padding(.horizontal, 8).frame(height: 26)
                .background(Capsule().fill(.white.opacity(0.08)))
            }
        }
    }

    @ViewBuilder private var status: some View {
        switch mirror.replyStates[item.id] {
        case .sending: ProgressView().controlSize(.mini)
        case .sent: Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(.green).help("Sent")
        case .failed: Image(systemName: "exclamationmark.circle.fill").font(.system(size: 11)).foregroundStyle(.red).help("Couldn't send")
        case nil: EmptyView()
        }
    }

    private func send() {
        guard !draft.isEmpty else { return }
        mirror.reply(item, text: draft)
        draft = ""
        replying = false
    }

    private func smallButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.secondaryText)
                .frame(width: 20, height: 20).background(Circle().fill(.white.opacity(0.08)))
        }
        .buttonStyle(PressableStyle()).help(help).accessibilityLabel(help)
    }
}
