#if os(iOS)
import SwiftUI

struct PhonePickRef: Identifiable, Hashable { let id = 0 }

struct PhonePickPage: View {
    var body: some View { Text("pick.title") }
}
#endif
