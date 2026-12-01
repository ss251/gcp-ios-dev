import SwiftUI

struct ContentView: View {
    @State private var model = CounterModel()

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Image(systemName: "cloud.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)

                    Text("Hello from Linux Cloud")
                        .font(.title2.weight(.semibold))
                        .accessibilityIdentifier("hello.title")

                    Text(model.statusLabel)
                        .font(.title.monospacedDigit().weight(.bold))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("hello.count")
                }
                .padding(.top, 16)

                HStack(spacing: 12) {
                    Button {
                        model.increment()
                    } label: {
                        Text("Increment")
                            .frame(minWidth: 110, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("hello.increment")

                    Button {
                        model.reset()
                    } label: {
                        Text("Reset")
                            .frame(minWidth: 88, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.count == 0)
                    .accessibilityIdentifier("hello.reset")
                }

                Spacer()
            }
            .padding()
            .navigationTitle("HelloCloud")
        }
    }
}

#Preview {
    ContentView()
}
