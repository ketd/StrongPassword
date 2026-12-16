import SwiftUI

struct StrengthPanel: View {
    let options: PasswordOptions
    let validation: String?

    private func level(for bits: Int) -> String {
        switch bits {
        case ..<60: "一般"
        case ..<90: "较强"
        default: "很强"
        }
    }

    var body: some View {
        if let validation {
            Text(validation)
                .font(.callout)
                .foregroundStyle(.red)
        } else {
            let bits = options.estimatedBits
            Text("预计强度 \(level(for: bits)) · \(bits) bits")
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(AppTheme.secondary)
                .help("根据当前长度、字符类型和生成规则保守估算")
        }
    }
}
