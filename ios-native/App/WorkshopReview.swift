import SwiftUI

struct WorkshopReview {
    let message: String
    let proceed: (() -> Void)?
    init(_ inspection: WorkshopInspection, completion: @escaping () -> Void) {
        message = inspection.details
        proceed = inspection.errors.isEmpty ? completion : nil
    }
}

extension View {
    func workshopReview(_ review: Binding<WorkshopReview?>) -> some View {
        alert(review.wrappedValue?.proceed == nil ? "请先修复剧本" : "导入前请核对",
              isPresented: Binding(get: { review.wrappedValue != nil }, set: { if !$0 { review.wrappedValue = nil } }),
              presenting: review.wrappedValue) { item in
            Button("返回检查", role: .cancel) {}
            if let proceed = item.proceed { Button("确认继续") { proceed() } }
        } message: { item in Text(item.message) }
    }
}
