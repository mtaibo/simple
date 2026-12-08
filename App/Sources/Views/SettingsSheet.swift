import SwiftUI

struct SettingsSheet: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ProgressStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var confirmReset = false

    var body: some View {
        @Bindable var settings = settings

        NavigationStack {
            List {
                Section("Juego") {
                    Toggle("Sonido", isOn: $settings.soundEnabled)

                    NavigationLink {
                        HapticsSettingsView()
                    } label: {
                        HStack {
                            Text("Vibración")
                            Spacer()
                            Text(settings.hapticsEnabled ? settings.hapticIntensity.label : "Desactivada")
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Aspecto") {
                    Picker("Tema", selection: $settings.appearance) {
                        ForEach(AppAppearance.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                }

                Section("Datos") {
                    Button("Reiniciar progreso", role: .destructive) {
                        confirmReset = true
                    }
                }

                Section {
                    HStack {
                        Text("Versión")
                        Spacer()
                        Text("0.2.0")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }
            .scrollIndicators(.hidden)
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Listo") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .alert("¿Reiniciar todo el progreso?", isPresented: $confirmReset) {
                Button("Cancelar", role: .cancel) {}
                Button("Reiniciar", role: .destructive) {
                    store.resetAll()
                }
            } message: {
                Text("Se borrarán tus niveles actuales y el historial local de retos diarios.")
            }
        }
    }
}

private struct HapticsSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings

        List {
            Section {
                Toggle("Vibración", isOn: $settings.hapticsEnabled)
            }

            if settings.hapticsEnabled {
                Section("Intensidad") {
                    Picker("Intensidad", selection: $settings.hapticIntensity) {
                        ForEach(HapticIntensity.allCases) { level in
                            Text(level.label).tag(level)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    .onChange(of: settings.hapticIntensity) { _, _ in
                        Haptics.shared.config = settings.hapticsConfig
                        Haptics.shared.disintegrate(duration: 0.24, overrideMode: .single)
                    }
                }

                Section("Arrastre de piezas") {
                    ForEach(DragHapticMode.allCases) { mode in
                        Button {
                            settings.dragHapticMode = mode
                            Haptics.shared.config = settings.hapticsConfig
                            if mode != .off {
                                Haptics.shared.pickup()
                            }
                        } label: {
                            HStack {
                                Text(mode.label)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if settings.dragHapticMode == mode {
                                    Image(systemName: "checkmark")
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                }

                Section("Desintegración en puerta") {
                    ForEach(DisintegrateHapticMode.allCases) { mode in
                        Button {
                            settings.disintegrateHapticMode = mode
                            Haptics.shared.config = settings.hapticsConfig
                            if mode != .off {
                                Haptics.shared.disintegrate(duration: 0.24, overrideMode: mode)
                            }
                        } label: {
                            HStack {
                                Text(mode.label)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if settings.disintegrateHapticMode == mode {
                                    Image(systemName: "checkmark")
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                }

                Section("Otros") {
                    Toggle("Al completar nivel", isOn: $settings.winHapticsEnabled)
                }
            }
        }
        .scrollIndicators(.hidden)
        .navigationTitle("Vibración")
        .navigationBarTitleDisplayMode(.inline)
    }
}
