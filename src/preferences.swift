// Janela de Preferências da Zara, feita em SwiftUI.

import AppKit
import SwiftUI

struct PreferencesView: View {
    @ObservedObject var settings: ZaraSettings

    var body: some View {
        TabView {
            GeneralTab(s: settings)
                .tabItem { Label("Geral", systemImage: "pawprint") }
            DesktopTab(s: settings)
                .tabItem { Label("Mesa", systemImage: "folder") }
            PomodoroTab(s: settings)
                .tabItem { Label("Pomodoro", systemImage: "timer") }
            AboutTab()
                .tabItem { Label("Sobre", systemImage: "info.circle") }
        }
        .padding(20)
        .frame(width: 480, height: 340)
    }
}

private struct GeneralTab: View {
    @ObservedObject var s: ZaraSettings

    var body: some View {
        Form {
            Picker("Tamanho:", selection: $s.scale) {
                Text("Pequena").tag(2.0)
                Text("Média").tag(3.0)
                Text("Grande").tag(4.0)
                Text("Gigante").tag(6.0)
            }
            Slider(value: $s.speed, in: 0.5...2.0, step: 0.25,
                   label: { Text("Velocidade:") },
                   minimumValueLabel: { Image(systemName: "tortoise") },
                   maximumValueLabel: { Image(systemName: "hare") })
            Divider()
            Toggle("Correr atrás do cursor quando você mexe o mouse perto dela", isOn: $s.chaseCursor)
            Toggle("Seguir o mouse sempre", isOn: $s.followMouse)
            Toggle("Passear por todos os monitores", isOn: $s.multiMonitor)
            Divider()
            Toggle("Abrir a Zara quando o Mac ligar", isOn: $s.launchAtLogin)
                .disabled(!LoginItem.isAvailable)
            if !LoginItem.isAvailable {
                Hint("Disponível a partir do macOS 13.")
            }
        }
    }
}

private struct DesktopTab: View {
    @ObservedObject var s: ZaraSettings

    var body: some View {
        Form {
            Toggle("Verificar a Mesa sozinha (a cada 5 minutos)", isOn: $s.autoCheckDesktop)
            Toggle("Perguntar antes de arrumar", isOn: $s.askBeforeOrganizing)
            Stepper(value: $s.messyThreshold, in: 3...50) {
                Text("Arrumar quando tiver \(s.messyThreshold) arquivos soltos ou mais")
            }
            Divider()
            Hint("Ela separa os arquivos soltos em pastas por tipo (Imagens, Documentos, Planilhas…) e nunca apaga nada. Para voltar tudo como estava, use “Desfazer última arrumação” no menu 🐾.")
        }
    }
}

private struct PomodoroTab: View {
    @ObservedObject var s: ZaraSettings

    var body: some View {
        Form {
            Stepper(value: $s.focusMinutes, in: 5...90, step: 5) {
                Text("Foco: \(s.focusMinutes) min")
            }
            Stepper(value: $s.shortBreakMinutes, in: 1...30) {
                Text("Pausa curta: \(s.shortBreakMinutes) min")
            }
            Stepper(value: $s.longBreakMinutes, in: 5...60, step: 5) {
                Text("Pausa longa: \(s.longBreakMinutes) min")
            }
            Stepper(value: $s.cyclesBeforeLong, in: 2...8) {
                Text("Pausa longa a cada \(s.cyclesBeforeLong) focos")
            }
            Toggle("Tocar um som quando cada etapa terminar", isOn: $s.pomodoroSound)
            Divider()
            Text("Focos concluídos hoje: \(s.focusToday)")
            Hint("Durante o foco a Zara fica sentadinha num canto e não te distrai. Na pausa ela brinca. Comece pelo menu 🐾 → Começar foco.")
        }
    }
}

private struct AboutTab: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    var body: some View {
        VStack(spacing: 10) {
            Text("🐾").font(.system(size: 44))
            Text("Zara").font(.title).bold()
            Text("Versão \(version)").foregroundColor(.secondary)
            Text("Uma cachorrinha em pixel art que vive na sua tela, arruma a sua Mesa e te acompanha no Pomodoro.")
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let url = URL(string: "https://github.com/annakarlasganderla/zara.app") {
                Link("Código no GitHub", destination: url)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct Hint: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Abre (ou traz para a frente) a janela de Preferências.
final class PreferencesWindowController {
    private var window: NSWindow?

    func show(settings: ZaraSettings) {
        if window == nil {
            let host = NSHostingController(rootView: PreferencesView(settings: settings))
            let w = NSWindow(contentViewController: host)
            w.title = "Preferências da Zara"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
