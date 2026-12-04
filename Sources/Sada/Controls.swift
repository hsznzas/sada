import SadaCore
import SwiftUI

/// One labelled slider row: name on the left, value on the right, a one-line hint under it.
struct KnobRow: View {
    let title: String
    @Binding var value: Double
    let range: ParamRange
    var step: Double? = nil
    let format: (Double) -> String
    var hint: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .font(.callout)
            // Snap to the step in the binding instead of Slider(step:), which draws a tick for every step.
            Slider(value: Binding(
                get: { value },
                set: { newValue in
                    guard let step else { value = newValue; return }
                    value = range.clamp((newValue / step).rounded() * step)
                }
            ), in: range.min...range.max)
            if let hint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

enum Fmt {
    static func dB(_ v: Double) -> String { String(format: "%+.1f dB", v) }
    static func cut(_ v: Double) -> String { v < 0.05 ? "off" : String(format: "−%.1f dB", v) }
    static func hz(_ v: Double) -> String { v >= 1000 ? String(format: "%.1f kHz", v / 1000) : String(format: "%.0f Hz", v) }
    static func ms(_ v: Double) -> String { String(format: "%.0f ms", v) }
    static func seconds(_ v: Double) -> String { String(format: "%.1f s", v) }
    static func percent(_ v: Double) -> String { String(format: "%.0f%%", v) }
    static func unit(_ v: Double) -> String { String(format: "%.0f%%", v * 100) }
    static func rate(_ v: Double) -> String { String(format: "%.2f Hz", v) }
    static func gate(_ v: Double) -> String { v < 0.5 ? "off" : String(format: "%.0f%%", v) }
}

/// A horizontal level meter from −60 dB to 0 dB.
struct LevelMeter: View {
    let label: String
    let db: Double
    var clipped = false

    private var fraction: Double { min(max((db + 60) / 60, 0), 1) }

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule()
                        .fill(LinearGradient(colors: [.green, .green, .yellow, .red], startPoint: .leading, endPoint: .trailing))
                        .frame(width: geo.size.width)
                        .mask(alignment: .leading) {
                            Capsule().frame(width: geo.size.width * fraction)
                        }
                }
            }
            .frame(height: 8)
            Circle()
                .fill(clipped ? Color.red : Color.secondary.opacity(0.25))
                .frame(width: 8, height: 8)
                .help(clipped ? "Too loud: lower Mic boost or move back from the mic. Click the meter to reset." : "Clip light")
        }
    }
}

/// A titled card with an on/off switch in its header.
struct EffectCard<Content: View>: View {
    let title: String
    let subtitle: String
    let systemImage: String
    @Binding var isOn: Bool
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Label(title, systemImage: systemImage)
                    .font(.headline)
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Toggle("", isOn: $isOn)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
            content
                .disabled(!isOn)
                .opacity(isOn ? 1 : 0.45)
        }
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }
}
