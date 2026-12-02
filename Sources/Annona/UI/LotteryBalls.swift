import SwiftUI

/// 追号号码的展示：中奖时拆成号码球，命中前区/后区用红色高亮；其余状态保持一行紧凑文本。
///
/// 只在「中奖」时拆球：未中奖的注数多，拆球会把追号列表撑得很高，也失去视觉重点。
struct LotteryBalls: View {
    let ticket: ChaseTicket
    let draw: LotteryDraw?
    var highlighted: Bool = false

    private var matchedFront: Set<Int> {
        guard let draw else { return [] }
        return Set(ticket.front).intersection(Set(draw.front))
    }

    private var matchedBack: Set<Int> {
        guard let draw else { return [] }
        return Set(ticket.back).intersection(Set(draw.back))
    }

    var body: some View {
        if highlighted, draw != nil {
            HStack(spacing: 2) {
                ForEach(ticket.front.sorted(), id: \.self) { number in
                    ball(number, matched: matchedFront.contains(number))
                }
                Text("+")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Tokens.textTertiary)
                    .padding(.horizontal, 1)
                ForEach(ticket.back.sorted(), id: \.self) { number in
                    ball(number, matched: matchedBack.contains(number))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(ticket.numbersText)
                .font(Tokens.Font.microMono)
                .foregroundStyle(Tokens.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private func ball(_ number: Int, matched: Bool) -> some View {
        Text(String(format: "%02d", number))
            .font(.system(size: 10, weight: matched ? .semibold : .regular).monospacedDigit())
            .foregroundStyle(matched ? Tokens.up : Tokens.textSecondary)
            .padding(.horizontal, 1.5)
            .padding(.vertical, 0.5)
            .background(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(matched ? Tokens.up.opacity(0.16) : .clear)
            )
    }
}
